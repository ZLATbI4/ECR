#import "Boost.m"
#import <sys/stat.h>
#import <Security/Security.h>
#import <signal.h>
#import <time.h>

static double clockSeconds(void) {
    return clock_gettime_nsec_np(CLOCK_MONOTONIC)/1e9;
}

#import "Session.m"

int main(void) {
    @autoreleasepool {
        if (geteuid()!=0) return 2;
        SecCodeRef code=NULL;
        CFDictionaryRef info=NULL;
        if (SecCodeCopySelf(kSecCSDefaultFlags,&code) ||
            SecCodeCopySigningInformation(code,kSecCSSigningInformation,&info)) return 2;
        CFRelease(code);
        NSDictionary *signature=CFBridgingRelease(info);
        NSString *team=signature[(__bridge NSString *)kSecCodeInfoTeamIdentifier];
        NSString *name=signature[(__bridge NSString *)kSecCodeInfoIdentifier];
        if (!team.length || !name.length) return 2;
        static NSXPCListener *listener;
        static Delegate *delegate;
        listener=[[NSXPCListener alloc] initWithMachServiceName:name];
        [listener setConnectionCodeSigningRequirement:[NSString stringWithFormat:
            @"anchor apple generic and identifier \"local.zlatych.ECR\" and certificate leaf[subject.OU] = \"%@\"",team]];
        delegate=[Delegate new];
        listener.delegate=delegate;
        static dispatch_source_t timer, termination;
        signal(SIGTERM,SIG_IGN);
        termination=dispatch_source_create(DISPATCH_SOURCE_TYPE_SIGNAL,SIGTERM,0,dispatch_get_main_queue());
        dispatch_source_set_event_handler(termination, ^{ exit(finish(0)); });
        dispatch_resume(termination);
        timer=dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER,0,0,dispatch_get_main_queue());
        dispatch_source_set_timer(timer,dispatch_time(DISPATCH_TIME_NOW,NSEC_PER_SEC),NSEC_PER_SEC,0);
        dispatch_source_set_event_handler(timer, ^{
            if (owner) {
                owner.status=tick(clockSeconds());
                if (!active) owner=nil;
            } else if (owned[0] || owned[1]) restore();
        });
        dispatch_resume(timer);
        [listener resume];
    }
    dispatch_main();
}
