// Separate executable. The monitoring app has no SMC write primitive.
// Require the known pair or an explicit single-fan count and validated SMC limits.
#import "../Sources/MacStats/Sensors.m"
#import <sys/sysctl.h>
#import <unistd.h>


static const uint32_t modes[] = {'F0Md','F1Md'};
static const uint32_t actualRPM[] = {'F0Ac','F1Ac'};
static const uint32_t targets[] = {'F0Tg','F1Tg'};
static const uint32_t lows[] = {'F0Mn','F1Mn'};
static const uint32_t highs[] = {'F0Mx','F1Mx'};
static BOOL owned[2];
static int fanCount;
static float minimumRPM, maximumRPM;

static float value(uint32_t key) {
    Packet p;
    if (!readKey(key,&p) || p.info.type != 'flt ' || p.info.size != 4) return NAN;
    float v;
    memcpy(&v,p.data,sizeof v);
    return v;
}

static int mode(int i) {
    Packet p;
    return readKey(modes[i],&p) && p.info.type == 'ui8 ' && p.info.size == 1 ? p.data[0] : -1;
}

static BOOL change(int i, BOOL target, float rpm) {
    Packet p;
    uint32_t key = target ? targets[i] : modes[i];
    if (!request((Packet){.key=key,.command=9},&p) ||
        p.info.type != (target ? 'flt ' : 'ui8 ') || p.info.size != (target ? 4 : 1)) return NO;
    Packet input = {.key=key,.info=p.info,.command=6};
    if (target) {
        if (!(rpm >= minimumRPM && rpm <= maximumRPM)) return NO;
        memcpy(input.data, &rpm, 4);
    } else input.data[0] = rpm != 0;
    return request(input,&p);
}

static BOOL restore(void) {
    if (!owned[0] && !owned[1]) return YES;
    // One automatic sample can precede a delayed manual-mode update.
    int stable=0;
    for (int attempt=0; attempt<12; attempt++) {
        BOOL automatic=YES;
        for (int i=0; i<fanCount; i++) if (owned[i]) {
            if (mode(i)!=0) {
                automatic=NO;
                change(i,NO,0);
            }
        }
        // Verify the same three automatic samples across the entire owned set.
        stable=automatic ? stable+1 : 0;
        if (stable==3) {
            owned[0]=owned[1]=NO;
            return YES;
        }
        usleep(100000);
    }
    return NO;
}

static float hottest(void) {
    uint32_t keys[] = {'Tp1h','Tp1l','Tp1p','Tp1t','Tp01','Tp05','Tp09','Tp0D','Tp0X','Tp0b','Tp0f','Tp0j','Tg0f','Tg0j','Tg1h'};
    float hot = 0;
    for (unsigned i=0; i<sizeof keys/sizeof *keys; i++) {
        float v=value(keys[i]);
        if (isfinite(v) && v>hot) hot=v;
    }
    return hot;
}

// All state lives on the daemon's serial queue. Profile changes preserve the
// original automatic targets, never the previous manual targets.
enum { Active = 100 };
static float floorRPM[2], requested[2], last[2];
static int threshold;
static BOOL high, active;
static double expiry, lastPulse;

static int finish(int status) {
    active=NO;
    return restore() ? status : 12;
}

// Retry readback after a transition, never reassert a conflicting target.
static int confirmFans(const float *goals, BOOL transition) {
    int lastFailure=0, stable=0;
    for (int attempt=0; attempt<(transition ? 10 : 1); attempt++) {
        int failed=0;
        for (int i=0;i<fanCount;i++) {
            if (mode(i)!=1 || (goals && !(fabsf(value(targets[i])-goals[i])<10)))
                failed |= 1<<i;
        }
        if (failed) lastFailure=failed;
        stable=failed ? 0 : stable+1;
        if (stable >= (transition ? 2 : 1)) return 0;
        if (transition) usleep(50000);
    }
    return 20 + lastFailure;
}

static int tick(double now) {
    if (!active) return finish(0);
    if (now >= expiry || now-lastPulse >= 10 || now < lastPulse) return finish(0);
    float hot=hottest();
    if (!(hot>=10 && hot<88) ||
        NSProcessInfo.processInfo.thermalState>=NSProcessInfoThermalStateSerious) return finish(8);
    high = threshold && hot >= (high ? threshold-5 : threshold);
    BOOL starting=!owned[0] && !owned[1];
    if (starting) {
        for (int i=0;i<fanCount;i++) {
            if (mode(i)!=0) return finish(9);
            owned[i]=YES;
            if (!change(i,NO,1)) return finish(20 + (1<<i));
        }
    }
    int error=confirmFans(starting ? NULL : last,starting);
    if (error) return finish(error);
    float goals[]={high ? maximumRPM : requested[0], high ? maximumRPM : requested[1]};
    BOOL changed=NO;
    for (int i=0;i<fanCount;i++) {
        if (goals[i]==last[i]) continue;
        if (!change(i,YES,goals[i])) return finish(20 + (1<<i));
        changed=YES;
    }
    if (changed) {
        error=confirmFans(goals,YES);
        if (error) return finish(error);
        memcpy(last,goals,sizeof last);
    }
    return Active;
}

static int applyProfile(int left, int right, int rule, int seconds, double now) {
    if (geteuid()!=0) return finish(2);
    if ((seconds!=-1 && (seconds<60 || seconds>3600)) ||
        (rule && (rule<45 || rule>80))) return finish(4);
    if (active && (now>=expiry || now-lastPulse>=10 || now<lastPulse)) return finish(0);
    if (!active) {
        if (owned[0] || owned[1]) return finish(12);
        NSDictionary *hardware=sensors();
        if (!hardware.count) return 5;
        if ([hardware[@"FNum"] isEqual:@1] && hardware[@"F0Ac"] && !hardware[@"F1Ac"]) {
            fanCount=1;
            minimumRPM=value(lows[0]);
            maximumRPM=value(highs[0]);
            if (!(minimumRPM>=0 && maximumRPM<=15000 && ceilf(minimumRPM)<floorf(maximumRPM))) return 6;
        } else if ([hardware[@"KnownPair"] boolValue]) {
            fanCount=2;
            minimumRPM=2317;
            maximumRPM=6800;
        } else return 3;
        for (int i=0;i<fanCount;i++) {
            if (mode(i)!=0 || value(lows[i])!=minimumRPM || value(highs[i])!=maximumRPM) return 6;
            float current=value(targets[i]);
            // Automatic mode can request zero even while a fan spins down.
            // Confirm that state before substituting the manual minimum.
            if (current==0 && minimumRPM>0) {
                float actual=value(actualRPM[i]);
                if (!(actual>=0 && actual<=maximumRPM*1.05f)) return 7;
                usleep(25000);
                if (mode(i)!=0) return 6;
                current=value(targets[i]);
                if (current==0) current=minimumRPM;
            }
            if (!(current>=minimumRPM && current<=maximumRPM)) return 7;
            floorRPM[i]=current;
            last[i]=NAN;
        }
    }
    // Zero in the unused XPC slot distinguishes a single request from a pair.
    if (left<minimumRPM || left>maximumRPM ||
        (fanCount==1 ? right!=0 : right<minimumRPM || right>maximumRPM)) return finish(6);
    requested[0]=fmaxf(floorRPM[0],left);
    requested[1]=fmaxf(floorRPM[1],right);
    threshold=rule;
    high=NO;
    lastPulse=now;
    expiry=seconds==-1 ? INFINITY : now+seconds;
    active=YES;
    return tick(now);
}
