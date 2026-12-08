// Test di logica di SimilFranz Monitor (cuore ObjC, solo Foundation). Esecuzione: scripts/test-mac.sh
// Back-port 04/12/2026 di core-tests (cuore Android, RunTests.kt): stesse suite nello stesso ordine; in coda i test solo iPad.
// Il vecchio tests/run-tests.m è sostituito: testState…testCuffError ora vengono dalle versioni Kotlin (più ampie),
// testUpdates (pacchetti .deb, solo iPad) è in TestsSoloIpad.m.
#import "Tests.h"

int main(int argc, const char *argv[]) {
    @autoreleasepool {
        RunTest("testState", testState); RunTest("testTransitions", testTransitions); RunTest("testWaveforms", testWaveforms);
        RunTest("testAlarms", testAlarms); RunTest("testAPI", testAPI); RunTest("testControl", testControl); RunTest("testDefib", testDefib);
        RunTest("testScenarios", testScenarios); RunTest("testSessionLog", testSessionLog); RunTest("testSpO2TempCrt", testSpO2TempCrt);
        RunTest("testMotion", testMotion); RunTest("testSites", testSites); RunTest("testCuffError", testCuffError);
        RunTest("testCrtAssess", testCrtAssess);
        RunTest("testAnalisi2111", testAnalisi2111);
        RunTest("testFunzioni2111", testFunzioni2111);
        RunTest("testExtraH2511", testExtraH2511);
        RunTest("testRcpDae2511", testRcpDae2511);
        RunTest("testIntegrazione2111", testIntegrazione2111);
        RunTest("testGuasti2211", testGuasti2211);
        RunTest("testOra2211", testOra2211);
        RunTest("testStoria2211", testStoria2211);
        RunTest("testAvvio2211", testAvvio2211);
        RunTest("testEtco2Rcp2211", testEtco2Rcp2211);
        RunTest("testEtco2Visibile2411", testEtco2Visibile2411);
        RunTest("testFixAnalisi2211", testFixAnalisi2211);
        RunTest("testFixAnalisi2211c", testFixAnalisi2211c);
        RunTest("testTransizioni2211", testTransizioni2211);
        RunTest("testEcg12_2211", testEcg12_2211);
        RunTest("testPolso2211", testPolso2211);
        RunTest("testDifetti2211", testDifetti2211);
        RunTest("testMancanti2211", testMancanti2211);
        RunTest("testRcpPeriodo2311", testRcpPeriodo2311);
        RunTest("testAudit2611", testAudit2611);
        // testTasti0112: non portato (serie di pressioni dei tasti fisici del guscio del Tab Active2: nessun equivalente sull'iPad)
        RunTest("testNotte0112", testNotte0112);
        RunTest("testTempiCritici0512", testTempiCritici0512);
        RunTest("testAllarmi0512", testAllarmi0512);
        RunTest("testFarmaci0512", testFarmaci0512);
        RunTest("testFarmaciMatrice0512", testFarmaciMatrice0512);
        RunTest("testAritmie0512", testAritmie0512);
        RunTest("testMetronomo0512", testMetronomo0512);
        // solo iPad
        RunTest("testUpdates", testUpdates);
        RunTest("testNetUpdate", testNetUpdate);
        RunTest("testSensoriDaSpento", testSensoriDaSpento);
        RunTest("testLiveApi", testLiveApi);
        RunTest("testApiIpad", testApiIpad);
        printf("\nTOTALE: %d ok, %d falliti\n", gPass, gFail);
        return gFail != 0 ? 1 : 0;
    }
}
