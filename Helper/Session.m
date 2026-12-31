@interface Session : NSObject <ECRFanService>
@property int status;
@property BOOL closed;
@end

// Only the owning connection can renew, change or release an override.
static Session *owner;
@implementation Session
- (void)applyLeft:(int)left right:(int)right threshold:(int)rule seconds:(int)seconds
            reply:(void (^)(int))reply {
    dispatch_async(dispatch_get_main_queue(), ^{
        if (self.closed || (owner && owner!=self)) { reply(6); return; }
        self.status=applyProfile(left,right,rule,seconds,clockSeconds());
        owner = active ? self : nil;
        reply(self.status);
    });
}
- (void)heartbeat:(void (^)(int))reply {
    dispatch_async(dispatch_get_main_queue(), ^{
        if (owner==self) {
            double now=clockSeconds();
            self.status=tick(now);
            if (active) lastPulse=now;
            else owner=nil;
        }
        reply(self.status);
    });
}
- (void)reset:(void (^)(int))reply {
    dispatch_async(dispatch_get_main_queue(), ^{
        if (owner && owner!=self) { reply(6); return; }
        // A failed start can race Reset. Return the current recovery result,
        // never the previous apply error. finish only touches owned fans.
        self.status=finish(0);
        owner=nil;
        reply(self.status);
    });
}
- (void)disconnect {
    dispatch_async(dispatch_get_main_queue(), ^{
        self.closed=YES;
        if (owner==self) { finish(0); owner=nil; }
    });
}
@end

@interface Delegate : NSObject <NSXPCListenerDelegate>
@end
@implementation Delegate
- (BOOL)listener:(NSXPCListener *)listener shouldAcceptNewConnection:(NSXPCConnection *)connection {
    struct stat console;
    if (stat("/dev/console",&console) || !console.st_uid ||
        console.st_uid!=connection.effectiveUserIdentifier) return NO;
    Session *session=[Session new];
    connection.exportedInterface=[NSXPCInterface interfaceWithProtocol:@protocol(ECRFanService)];
    connection.exportedObject=session;
    connection.invalidationHandler=^{ [session disconnect]; };
    connection.interruptionHandler=^{ [session disconnect]; };
    [connection resume];
    return YES;
}
@end
