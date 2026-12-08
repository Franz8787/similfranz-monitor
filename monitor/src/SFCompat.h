// similFranz Monitor — accesso PROTETTO ai campi e ai metodi del cuore aggiunti dal porting Android (04/12/2026).
// Le viste usano il nome Kotlin come selettore ObjC atteso (es. s.scenarioEnded -> [s scenarioEnded]); se il cuore
// in questa build non lo ha ancora, si usa il valore di ripiego e la vista si comporta come prima (nessun crash).
// Costo: respondsToSelector + valueForKey (microsecondi): va bene nel giro lento (4 Hz) e per pochi campi a fotogramma.
#import <Foundation/Foundation.h>
#import <objc/message.h>

static inline BOOL SFHas(id o, NSString *sel) { return o && sel && [o respondsToSelector:NSSelectorFromString(sel)]; }
static inline id SFObj(id o, NSString *k) { return SFHas(o, k) ? [o valueForKey:k] : nil; }
static inline NSInteger SFInt(id o, NSString *k, NSInteger def) {
    id v = SFObj(o, k); return [v respondsToSelector:@selector(integerValue)] ? [v integerValue] : def;
}
static inline double SFDbl(id o, NSString *k, double def) {
    id v = SFObj(o, k); return [v respondsToSelector:@selector(doubleValue)] ? [v doubleValue] : def;
}
static inline BOOL SFBool(id o, NSString *k, BOOL def) {
    id v = SFObj(o, k); return [v respondsToSelector:@selector(boolValue)] ? [v boolValue] : def;
}
static inline NSString *SFStr(id o, NSString *k) { id v = SFObj(o, k); return [v isKindOfClass:[NSString class]] ? v : nil; }
static inline NSArray *SFArr(id o, NSString *k) { id v = SFObj(o, k); return [v isKindOfClass:[NSArray class]] ? v : nil; }

// s.technicalAlarms.contains(k) (Kotlin) -> [s technicalAlarms] NSArray o NSSet di stringhe
static inline BOOL SFTech(id s, NSString *kind) {
    id v = SFObj(s, @"technicalAlarms");
    if ([v isKindOfClass:[NSArray class]] || [v isKindOfClass:[NSSet class]]) return [v containsObject:kind];
    if ([v isKindOfClass:[NSDictionary class]]) return [v objectForKey:kind] != nil;
    return NO;
}
// s.fault("battery_low") (Kotlin) -> -[SLSnapshot fault:] oppure [s deviceFaults] (NSArray/NSSet/NSDictionary)
static inline BOOL SFFault(id s, NSString *name) {
    if (s && [s respondsToSelector:NSSelectorFromString(@"fault:")])
        return ((BOOL (*)(id, SEL, NSString *))objc_msgSend)(s, NSSelectorFromString(@"fault:"), name);
    id v = SFObj(s, @"deviceFaults");
    if ([v isKindOfClass:[NSArray class]] || [v isKindOfClass:[NSSet class]]) return [v containsObject:name];
    if ([v isKindOfClass:[NSDictionary class]]) return [[v objectForKey:name] boolValue];
    return NO;
}
// chiamata protetta a un metodo con un argomento oggetto che ritorna un oggetto (es. trendSince..., SLDeviceFaultScreen)
static inline id SFCall1(id o, NSString *sel, id arg) {
    SEL s = NSSelectorFromString(sel);
    if (!o || ![o respondsToSelector:s]) return nil;
    return ((id (*)(id, SEL, id))objc_msgSend)(o, s, arg);
}
static inline id SFCall0(id o, NSString *sel) {
    SEL s = NSSelectorFromString(sel);
    if (!o || ![o respondsToSelector:s]) return nil;
    return ((id (*)(id, SEL))objc_msgSend)(o, s);
}
