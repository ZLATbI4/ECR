#import "MacStats.h"
#import <sys/sysctl.h>
#import <IOKit/IOKitLib.h>

// Read-only AppleSMC user client. Commands 9, 8 and 5 fetch metadata, key and value.
typedef struct {
    uint32_t key;
    uint8_t version[6];
    uint16_t padding;
    uint32_t limits[4];
    struct { uint32_t size, type; uint8_t flags; } info;
    uint8_t result, status, command;
    uint32_t index;
    uint8_t data[32];
} Packet;
_Static_assert(sizeof(Packet)==80, "SMC ABI");
static io_connect_t port;
static BOOL request(Packet input, Packet *output) {
    size_t size = sizeof(Packet);
    return IOConnectCallStructMethod(port,2,&input,sizeof input,output,&size)==0 && size==sizeof(Packet) && !output->result;
}
static BOOL readKey(uint32_t key, Packet *value) {
    Packet meta;
    if (!request((Packet){.key=key,.command=9},&meta) || meta.info.size>32 ||
        !request((Packet){.key=key,.info=meta.info,.command=5},value)) return NO;
    value->info = meta.info;
    return YES;
}
// Readback is independent of the key catalog. Fail closed on missing or
// malformed modes and never substitute the previous sample.
static NSDictionary *modeValues(BOOL single, BOOL (*read)(uint32_t, Packet *)) {
    NSMutableDictionary *result = [NSMutableDictionary new];
    for (int i = 0; i < (single ? 1 : 2); i++) {
        Packet p = {0};
        if (read(i ? 'F1Md' : 'F0Md', &p) && p.info.type == 'ui8 ' && p.info.size == 1)
            result[i ? @"F1Md" : @"F0Md"] = @(p.data[0]);
    }
    return result;
}

// Only poll the keys exposed in the UI. Other T* keys include calibration data.
static BOOL monitored(uint32_t key) {
    switch (key) {
        case 'Tp1h': case 'Tp1l': case 'Tp1p': case 'Tp1t':
        case 'Tp01': case 'Tp05': case 'Tp09': case 'Tp0D':
        case 'Tp0X': case 'Tp0b': case 'Tp0f': case 'Tp0j':
        case 'Tg0f': case 'Tg0j': case 'Tg1h': case 'TB1T': case 'TB2T':
        case 'TW0P': case 'TaLP': case 'TaRF': case 'Ts0P': case 'Ts1P':
        case 'TH0x': case 'PSTR': case 'VP0R': case 'IPBR':
        case 'F0Ac': case 'F1Ac': case 'F0Mn': case 'F1Mn':
        case 'F0Mx': case 'F1Mx': case 'F0Tg': case 'F1Tg': return YES;
        default: return NO;
    }
}

static NSDictionary *discover(void) {
    Packet p;
    if (!readKey('#KEY', &p)) return nil;
    uint32_t count = OSReadBigInt32(p.data, 0);
    NSMutableDictionary *list = [NSMutableDictionary new];
    for (uint32_t i = 0; i < MIN(count, 20000); i++) {
        if (!request((Packet){.command=8, .index=i}, &p)) continue;
        uint32_t key = p.key;
        if (!monitored(key)) continue;
        if (!request((Packet){.key=key, .command=9}, &p) ||
            p.info.size != 4 || p.info.type != 'flt ') continue;
        uint32_t raw = CFSwapInt32HostToBig(key);
        NSString *name = [[NSString alloc] initWithBytes:&raw length:4 encoding:NSASCIIStringEncoding];
        if (name) list[name] = @(key);
    }
    return list.count ? list : nil;
}
static BOOL knownFanPair(void) {
    char model[64]={0};
    size_t n=sizeof model;
    return !sysctlbyname("hw.model",model,&n,NULL,0) && !strcmp(model,"Mac14,5");
}

static BOOL connected(void) {
    if (!port) {
        io_service_t service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSMC"));
        if (!service) return NO;
        kern_return_t result = IOServiceOpen(service, mach_task_self(), 0, &port);
        IOObjectRelease(service);
        if (result) { port = 0; return NO; }
    }
    return YES;
}

NSDictionary *readFanModes(BOOL single) {
    if (!connected()) return @{};
    return modeValues(single, readKey);
}

NSDictionary *sensors(void) {
    static NSDictionary *keys;
    if (!connected()) return @{};
    if (!keys) keys = discover();
    NSMutableDictionary *values = [NSMutableDictionary new];
    for (NSString *name in keys) {
        uint32_t key = [keys[name] unsignedIntValue];
        Packet p;
        if (!request((Packet){.key=key, .info.size=4, .command=5}, &p)) continue;
        float v;
        memcpy(&v, p.data, sizeof v);
        // Sleeping Apple Silicon clusters report sentinel values such as 4.633 and 6.7.
        if (!isfinite(v) || (key>>24=='T' && (v<10 || v>130)) ||
            (key>>24=='F' && (v<0 || v>15000))) continue;
        values[name] = @(v);
    }
    Packet count;
    if (readKey('FNum', &count) && count.info.type == 'ui8 ' && count.info.size == 1)
        values[@"FNum"] = @(count.data[0]);
    int fans = values[@"FNum"] ? MIN(2, [values[@"FNum"] intValue]) : 2;
    for (int i = 0; i < fans; i++) {
        uint32_t key = i ? 'F1Md' : 'F0Md';
        Packet p;
        if (readKey(key, &p) && p.info.type == 'ui8 ' && p.info.size == 1)
            values[i ? @"F1Md" : @"F0Md"] = @(p.data[0]);
    }
    if (!values.count) { IOServiceClose(port); port = 0; keys = nil; }
    static dispatch_once_t once;
    static BOOL pair;
    dispatch_once(&once, ^{ pair = knownFanPair(); });
    if (pair && (!values[@"FNum"] || [values[@"FNum"] isEqual:@2])) values[@"KnownPair"] = @YES;
    return values;
}
