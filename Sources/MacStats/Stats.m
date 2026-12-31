#import "MacStats.h"
#import <IOKit/IOKitLib.h>
#import <mach/mach.h>
#import <ifaddrs.h>
#import <net/if.h>
#import <net/if_mib.h>
#import <arpa/inet.h>
#import <sys/sysctl.h>
#import <libproc.h>

NSDictionary *memoryStats(void) {
    vm_statistics64_data_t vm = {0};
    mach_msg_type_number_t count = HOST_VM_INFO64_COUNT;
    mach_port_t host = mach_host_self();
    kern_return_t result = host_statistics64(host, HOST_VM_INFO64, (host_info64_t)&vm, &count);
    mach_port_deallocate(mach_task_self(), host);
    if (result) return @{};
    struct xsw_usage swap = {0};
    size_t size = sizeof swap;
    sysctlbyname("vm.swapusage", &swap, &size, NULL, 0);
    int pressure = 0;
    size = sizeof pressure;
    sysctlbyname("kern.memorystatus_vm_pressure_level", &pressure, &size, NULL, 0);
    uint64_t page = vm_page_size;
    return @{@"anonymous": @(vm.internal_page_count * page), @"purgeable": @(vm.purgeable_count * page),
             @"wired": @(vm.wire_count * page), @"compressed": @(vm.compressor_page_count * page),
             @"files": @(vm.external_page_count * page), @"free": @(vm.free_count * page),
             @"active": @(vm.active_count * page), @"inactive": @(vm.inactive_count * page),
             @"ins": @(vm.pageins), @"outs": @(vm.pageouts), @"swap": @(swap.xsu_used),
             @"swapTotal": @(swap.xsu_total), @"pressure": @(pressure)};
}
// Even NET_RT_IFLIST2 can return counters truncated to 32 bits on macOS 27.
NSDictionary *networkStats(void) {
    NSMutableDictionary *rows = [NSMutableDictionary new];
    struct if_nameindex *list = if_nameindex();
    if (!list) return rows;
    for (struct if_nameindex *item = list; item->if_index; item++) {
        int mib[] = {CTL_NET, PF_LINK, NETLINK_GENERIC, IFMIB_IFDATA, item->if_index, IFDATA_GENERAL};
        struct ifmibdata row;
        size_t size = sizeof row;
        if (sysctl(mib, 6, &row, &size, NULL, 0) || size != sizeof row ||
            row.ifmd_flags & IFF_LOOPBACK || !(row.ifmd_flags & IFF_UP)) continue;
        struct if_data64 data = row.ifmd_data;
        rows[@(item->if_name)] = @[@(data.ifi_ibytes), @(data.ifi_obytes)];
    }
    if_freenameindex(list);
    return rows;
}
NSDictionary *localAddresses(void) {
    struct ifaddrs *list;
    if (getifaddrs(&list)) return @{};
    NSMutableDictionary *addresses = [NSMutableDictionary new];
    for (struct ifaddrs *p = list; p; p = p->ifa_next) {
        if (!p->ifa_addr || p->ifa_addr->sa_family != AF_INET) continue;
        char address[INET_ADDRSTRLEN];
        if (inet_ntop(AF_INET, &((struct sockaddr_in *)p->ifa_addr)->sin_addr, address, sizeof address))
            addresses[@(p->ifa_name)] = @(address);
    }
    freeifaddrs(list);
    return addresses;
}
static id property(io_object_t service, NSString *name) {
    return CFBridgingRelease(IORegistryEntryCreateCFProperty(service, (__bridge CFStringRef)name, NULL, 0));
}
NSDictionary *batteryStats(void) {
    io_service_t battery = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSmartBattery"));
    if (!battery) return @{};
    NSMutableDictionary *values = [NSMutableDictionary new];
    id installed = property(battery, @"BatteryInstalled");
    if ([installed isKindOfClass:NSNumber.class] && ![installed boolValue]) {
        IOObjectRelease(battery);
        return @{};
    }
    values[@"Present"] = @YES;
    for (NSString *key in @[@"CurrentCapacity", @"MaxCapacity", @"CycleCount"]) {
        id value = property(battery, key);
        if ([value isKindOfClass:NSNumber.class]) values[key] = value;
    }
    IOObjectRelease(battery);
    return values;
}

// Only rank visible memory rows.
void enumerateMemoryLeaders(void (^visit)(const char *, int, uint64_t)) {
    enum { limit = 5 };
    struct Entry { pid_t pid; uint64_t bytes; char name[256]; } top[limit] = {0};
    int capacity = proc_listallpids(NULL, 0) + 64;
    if (capacity <= 0) return;
    NSMutableData *data = [NSMutableData dataWithLength:capacity * sizeof(pid_t)];
    pid_t *pids = data.mutableBytes;
    int count = proc_listallpids(pids, (int)data.length);
    for (int i = 0; i < MIN(count, capacity); i++) {
        struct rusage_info_v2 r;
        if (proc_pid_rusage(pids[i], RUSAGE_INFO_V2, (rusage_info_t *)&r) ||
            r.ri_phys_footprint <= top[limit - 1].bytes) continue;
        struct Entry candidate = {.pid = pids[i], .bytes = r.ri_phys_footprint};
        if (proc_name(candidate.pid, candidate.name, sizeof candidate.name) <= 0) continue;
        int j = limit - 1;
        while (j > 0 && top[j - 1].bytes < candidate.bytes) {
            top[j] = top[j - 1];
            j--;
        }
        top[j] = candidate;
    }
    for (int i = 0; i < limit && top[i].bytes; i++) {
        visit(top[i].name, top[i].pid, top[i].bytes);
    }
}
