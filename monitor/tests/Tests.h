// Dichiarazioni delle suite di test (back-port di core-tests, ordine di RunTests.kt) e degli aiuti condivisi fra suite.
#import "Support.h"
@class SFSessionLog, WaveformEngine;

void testState(void); void testTransitions(void); void testWaveforms(void); void testAlarms(void);
void testAPI(void); void testControl(void); void testDefib(void); void testScenarios(void); void testSessionLog(void);
void testSpO2TempCrt(void); void testMotion(void); void testSites(void); void testCuffError(void); void testCrtAssess(void);
void testAnalisi2111(void); void testFunzioni2111(void); void testExtraH2511(void); void testRcpDae2511(void);
void testIntegrazione2111(void); void testGuasti2211(void); void testOra2211(void); void testStoria2211(void);
void testAvvio2211(void); void testEtco2Rcp2211(void); void testEtco2Visibile2411(void); void testFixAnalisi2211(void);
void testFixAnalisi2211c(void); void testTransizioni2211(void); void testEcg12_2211(void); void testPolso2211(void);
void testDifetti2211(void); void testMancanti2211(void); void testRcpPeriodo2311(void); void testMetronomo0512(void); void testAudit2611(void);
void testNotte0112(void); void testTempiCritici0512(void); void testAllarmi0512(void); void testFarmaci0512(void); void testFarmaciMatrice0512(void); void testAritmie0512(void);
// solo iPad (TestsSoloIpad.m): nessun equivalente Kotlin
void testUpdates(void); void testNetUpdate(void); void testSensoriDaSpento(void); void testLiveApi(void); void testApiIpad(void);

// aiuti condivisi
BOOL LogHas(SFSessionLog *l, NSString *needle);                                  // TestsApi.m
NSInteger CountBeats(WaveformEngine *e, double t0, double secs, double thr);    // TestsModello.m
