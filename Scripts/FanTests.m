// Compile-time doubles only. Does not open an SMC connection or require root.
#import "../Sources/MacStats/Sensors.m"
#import <sys/sysctl.h>
#import <sys/stat.h>
#import <unistd.h>
#import <assert.h>
static int modesTest[2], failedFan=-1, refuseReset=0, mutations=0;
static int lagReads, ignoredMode=-1, rejectedTarget=-1, targetWrites;
static int countTest=2, delayedResetReads;
static float rpmTest[2], actualTest[2], temp=55;
static int simulatedMode(uint32_t key) { return (key>>16 & 255)=='1'; }
static BOOL fakeRead(uint32_t key, Packet *p) {
    int i=simulatedMode(key);
    if (countTest==1 && key>>24=='F') assert(i==0);
    p->info.type=(key&65535)=='Md' ? 'ui8 ' : 'flt ';
    p->info.size=(key&65535)=='Md' ? 1 : 4;
    float v=temp;
    if ((key&65535)=='Ac') v=actualTest[i];
    if ((key&65535)=='Mn') v=countTest==1 ? 1200 : 2317;
    if ((key&65535)=='Mx') v=countTest==1 ? 5200 : 6800;
    if ((key&65535)=='Tg') {
        v=rpmTest[i];
        if (i==0 && v==6800 && lagReads>0) { lagReads--; v=2317; }
    }
    memcpy(p->data,&v,4);
    if ((key&65535)=='Md') {
        // The left fan reverts to manual while the right one is still settling.
        if (i==1 && delayedResetReads>0) {
            if (--delayedResetReads==0) modesTest[0]=1;
            p->data[0]=1;
        } else p->data[0]=modesTest[i];
    }
    return YES;
}
static BOOL fakeRequest(Packet in, Packet *p) {
    int i=simulatedMode(in.key);
    if (countTest==1) assert(i==0);
    BOOL isMode=(in.key&65535)=='Md';
    if (in.command==9) {
        p->info.type=isMode ? 'ui8 ' : 'flt ';
        p->info.size=isMode ? 1 : 4;
        return YES;
    }
    assert(in.command==6);
    mutations++;
    if (isMode) {
        if (!in.data[0] && refuseReset) return NO;
        if (i!=ignoredMode) modesTest[i]=in.data[0];
    } else {
        targetWrites++;
        if (failedFan==i) return NO;
        if (rejectedTarget==i) return YES;
        memcpy(&rpmTest[i],in.data,4);
    }
    return YES;
}
#define request fakeRequest
#define readKey fakeRead
#define sensors() (countTest==2 ? @{@"KnownPair":@YES} : @{@"FNum":@(countTest),@"F0Ac":@0})
#define geteuid() 0
#import "../Helper/Boost.m"

#undef geteuid
static double clockSeconds(void) { return 1; }
#import "../Helper/Session.m"

static NSXPCConnection *client(NSXPCListener *listener) {
    NSXPCConnection *link=[[NSXPCConnection alloc] initWithListenerEndpoint:listener.endpoint];
    link.remoteObjectInterface=[NSXPCInterface interfaceWithProtocol:@protocol(ECRFanService)];
    [link resume];
    return link;
}

// Two independent anonymous clients exercise the real message interface and
// serialization. All controller calls still use the compile-time doubles above.
static void checkMessages(void) {
    NSXPCListener *listener=[NSXPCListener anonymousListener];
    Delegate *delegate=[Delegate new];
    listener.delegate=delegate;
    [listener resume];
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_DEFAULT,0), ^{
        @autoreleasepool {
            NSXPCConnection *a=client(listener), *b=client(listener);
            void (^fail)(NSError *)=^(NSError *error){ abort(); };
            id<ECRFanService> one=[a synchronousRemoteObjectProxyWithErrorHandler:fail];
            id<ECRFanService> two=[b synchronousRemoteObjectProxyWithErrorHandler:fail];
            void (^running)(int)=^(int status){ assert(status==Active); };
            [one applyLeft:6800 right:6800 threshold:0 seconds:-1 reply:running];
            [two applyLeft:4558 right:4558 threshold:0 seconds:900 reply:^(int s){ assert(s==6); }];
            [two reset:^(int s){ assert(s==6); }];
            [one heartbeat:running];
            [one applyLeft:4558 right:4558 threshold:0 seconds:900 reply:running];
            [one reset:^(int s){ assert(s==0); }];
            [one reset:^(int s){ assert(s==0); }];
            [one applyLeft:100 right:4558 threshold:0 seconds:900 reply:^(int s){ assert(s==6); }];
            [one reset:^(int s){ assert(s==0); }];
            [two applyLeft:4558 right:4558 threshold:0 seconds:900 reply:running];
            [b invalidate];
            [a invalidate];
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW,NSEC_PER_SEC),dispatch_get_main_queue(), ^{
                assert(!owner && !active && !modesTest[0] && !modesTest[1]);
                [listener invalidate];
                (void)delegate;
                puts("Fan XPC ownership, switching and disconnect passed");
                exit(0);
            });
        }
    });
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,5*NSEC_PER_SEC),dispatch_get_main_queue(), ^{ abort(); });
}
static BOOL missingRight(uint32_t key, Packet *p) {
    assert(key == 'F0Md' || key == 'F1Md');
    return key == 'F0Md' && fakeRead(key, p);
}

int main(void) {
    @autoreleasepool {
        assert(modeValues(NO, missingRight).count == 1);
        assert(modeValues(YES, fakeRead).count == 1);
        assert(modeValues(NO, fakeRead).count == 2);
        modesTest[1] = 1;
        assert([modeValues(NO, fakeRead)[@"F1Md"] intValue] == 1);
        modesTest[1] = 0;
        assert(mutations == 0);
        rpmTest[0]=2317; rpmTest[1]=2502;
        assert(applyProfile(2000,6800,0,60,0)==6 && mutations==0);
        assert(applyProfile(4558,6800,0,0,0)==4 && mutations==0);
        modesTest[0]=1;
        assert(applyProfile(4558,6800,0,60,0)==6 && mutations==0);
        modesTest[0]=0; temp=98;
        assert(applyProfile(4558,6800,0,60,0)==8 && mutations==0);
        temp=55;
        owned[0]=owned[1]=YES;
        delayedResetReads=4;
        assert(restore() && !modesTest[0] && !modesTest[1]);
        ignoredMode=1;
        assert(applyProfile(6800,6800,0,-1,0)==22 && targetWrites==0);
        assert(!modesTest[0] && !modesTest[1]);
        ignoredMode=-1; rejectedTarget=1;
        assert(applyProfile(6800,6800,0,-1,0)==22 && !modesTest[0] && !modesTest[1]);
        rejectedTarget=-1; rpmTest[0]=2317;
        failedFan=1;
        assert(applyProfile(4558,6800,0,60,0)==22 && !modesTest[0] && !modesTest[1]);
        failedFan=0;
        assert(applyProfile(6800,6800,0,-1,0)==21 && !modesTest[0] && !modesTest[1]);
        failedFan=-1; lagReads=3;
        assert(applyProfile(6800,6800,0,-1,0)==Active);
        assert(lagReads==0 && rpmTest[0]==6800 && rpmTest[1]==6800);
        assert(applyProfile(4558,4558,0,60,1)==Active && rpmTest[0]==4558 && rpmTest[1]==4558);
        assert(applyProfile(2317,2317,0,60,2)==Active && rpmTest[1]==2502);
        temp=79;
        assert(applyProfile(4558,4558,70,60,3)==Active && rpmTest[0]==6800);
        temp=66;
        assert(tick(4)==Active && rpmTest[0]==6800);
        temp=64;
        assert(tick(5)==Active && rpmTest[0]==4558);
        refuseReset=1;
        assert(finish(0)==12);
        refuseReset=0;
        assert(finish(0)==0 && !modesTest[0] && !modesTest[1]);
        assert(applyProfile(4558,6800,0,-1,0)==Active);
        assert(tick(10)==0 && !modesTest[0] && !modesTest[1]);
        assert(applyProfile(4558,6800,0,60,0)==Active);
        lastPulse=59;
        assert(tick(60)==0 && !active);
        assert(applyProfile(4558,6800,0,-1,0)==Active);
        temp=90;
        assert(tick(1)==8 && !modesTest[0] && !modesTest[1]);
        temp=55;
        rpmTest[0]=rpmTest[1]=0;
        int beforeIdle=mutations;
        int idleResult=applyProfile(6800,6800,0,-1,0);
        printf("Idle High status %d, writes %d\n",idleResult,mutations-beforeIdle);
        if (idleResult!=Active) return 1;
        assert(rpmTest[0]==6800 && rpmTest[1]==6800);
        assert(finish(0)==0 && !modesTest[0] && !modesTest[1]);
        rpmTest[0]=0; rpmTest[1]=5200;
        assert(applyProfile(4558,4558,0,-1,0)==Active);
        assert(rpmTest[0]==4558 && rpmTest[1]==5200);
        assert(finish(0)==0);
        rpmTest[0]=0; actualTest[0]=3700;
        assert(applyProfile(6800,6800,0,-1,0)==Active);
        assert(finish(0)==0);
        beforeIdle=mutations;
        rpmTest[0]=0; actualTest[0]=NAN;
        assert(applyProfile(6800,6800,0,-1,0)==7);
        actualTest[0]=0;
        float invalid[]={NAN, -1, 100, 6801};
        for (int i=0;i<4;i++) {
            rpmTest[0]=invalid[i];
            assert(applyProfile(6800,6800,0,-1,0)==7);
        }
        assert(mutations==beforeIdle);
        rpmTest[0]=rpmTest[1]=0;
        puts("Fan controller simulation passed");
        temp=55;
        int before=mutations;
        countTest=0;
        assert(applyProfile(3200,0,0,-1,0)==3 && mutations==before);
        countTest=1;
        rpmTest[0]=1400;
        assert(applyProfile(5201,0,0,-1,0)==6 && mutations==before);
        assert(applyProfile(3200,3200,0,-1,0)==6 && mutations==before);
        assert(applyProfile(1200,0,0,-1,0)==Active && rpmTest[0]==1400);
        assert(applyProfile(3200,0,70,-1,1)==Active && rpmTest[0]==3200);
        temp=75;
        assert(tick(2)==Active && rpmTest[0]==5200);
        assert(finish(0)==0 && modesTest[0]==0);
        rpmTest[0]=1400; rejectedTarget=0;
        assert(applyProfile(3200,0,0,-1,3)==21 && modesTest[0]==0);
        rejectedTarget=-1; countTest=2; temp=55; rpmTest[0]=2317;
        puts("Single fan bounds, readback and recovery passed");
        checkMessages();
    }
    dispatch_main();
}
