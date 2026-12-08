// similFranz Controller — «Storia Sim»: bozza del debriefing (titolo, squadra), simulazioni salvate su questo iPad
// (~/Library/SimilFranz_Controller/storia/*.json), PDF («verbale», ~/Library/SimilFranz_Controller/Storia Sim/*.pdf),
// invio all'archivio del monitor (/api/v1/archive) e sincronizzazione. Portato da CtlStoria.kt (Android).
#import <Foundation/Foundation.h>
@class CtlModel;

NSString *CtlStoriaPdfDir(void);

@interface CtlStoria : NSObject
- (instancetype)initWithModel:(CtlModel *)m;
// bozza
@property (nonatomic, copy) NSString *draftTitle;                          // nil = proposta automatica
@property (nonatomic, readonly) NSMutableArray<NSMutableDictionary *> *team; // {name, role, achieved, reinforce}
@property (nonatomic, readonly, copy) NSString *scenarioName, *stateName;
@property (nonatomic, readonly) NSInteger rev;                             // cresce a ogni cambiamento delle simulazioni salvate
@property (nonatomic, readonly, copy) NSString *status;                     // esito dell'ultima sincronizzazione (riga discreta) o nil
- (void)saveDraft;
- (void)clearDraft;
- (NSString *)autoTitle;
- (NSString *)title;
- (void)noteScenario:(NSDictionary *)sc;
- (void)noteState:(NSString *)name;
- (void)addMember;
- (void)removeMember:(NSInteger)i;
- (void)setMember:(NSInteger)i key:(NSString *)key value:(NSString *)v;
// record
- (NSMutableDictionary *)buildRecord;
- (NSDictionary *)load:(NSString *)ident;
- (NSArray<NSDictionary *> *)list;                                         // più recenti prima (con _local)
@property (nonatomic, readonly) NSInteger unsentCount;
- (NSString *)pdfName:(NSDictionary *)rec;
- (NSString *)pdfPath:(NSDictionary *)rec;                                 // nil se il PDF non c'è ancora
- (void)makePdf:(NSDictionary *)rec done:(void (^)(NSString *path))done;  // in secondo piano; done sul main thread
- (void)save:(NSDictionary *)rec done:(void (^)(NSDictionary *saved))done;
- (void)remove:(NSString *)ident;
- (void)sync:(BOOL)force;
@end
