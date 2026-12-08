// SimulaFranz_Monitor — log diagnostico su file (leggibile via SSH/USB):
//   /var/mobile/Library/Caches/SimulaFranz_Monitor.log  (max ~256 KB, poi ruota)
#import <Foundation/Foundation.h>

void SFLog(NSString *format, ...) NS_FORMAT_FUNCTION(1, 2);
// ANDROID (fix analisi 22/11, F3): destinazione aggiuntiva delle righe (SFLog.sink del Kotlin), per i test; nil = nessuna.
typedef void (^SFLogSink)(NSString *line);
FOUNDATION_EXPORT SFLogSink SFLogGetSink(void);
FOUNDATION_EXPORT void SFLogSetSink(SFLogSink sink);
