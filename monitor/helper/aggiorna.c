// Aiutante di installazione di un'app similFranz (setuid root, installato dal pacchetto dell'app stessa).
// Stesso sorgente per Monitor, Controller e Pocket: build.sh lo compila con PKG, DEB, LOG, PROC e SCHEME dell'app.
// L'app (utente mobile) non può usare dpkg: lascia il .deb in un percorso FISSO e avvia questo programma, che
//   1. diventa root, ripulisce l'ambiente;
//   2. accetta il file solo se dpkg-deb dice che è il pacchetto di questa app (PKG) per iphoneos-arm;
//   3. si stacca dall'app (che verrà chiusa) e CONSERVA la versione installata in un .deb ricostruito dai file installati
//      (/var/lib/similfranz/<app>/precedente.deb, solo root);
//   4. installa con dpkg, chiude e riapre l'app;
//   5. aspetta che l'app nuova dica «sono partita» (file similfranz-avvio-<app>.ok con la sua versione, scritto dall'app
//      dopo qualche secondo di vita): se non arriva entro ATTESA secondi, o se dpkg fallisce, reinstalla la versione
//      conservata e riapre quella;
//   6. scrive l'esito in similfranz-esito-<app>.txt (l'app lo mostra una volta all'avvio).
// Non accetta argomenti né percorsi: nient'altro può essere installato tramite lui.
// (05/12/2026: aggiornamento con un clic da GitHub, ritorno alla versione precedente, limite 64 MB: il monitor 0.15 è 4,7 MB.)
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
#include <fcntl.h>
#include <sys/stat.h>
#include <signal.h>

#if !defined(PKG) || !defined(DEB) || !defined(LOG) || !defined(PROC) || !defined(SCHEME)
#error "compilare con -DPKG=… -DDEB=… -DLOG=… -DPROC=… -DSCHEME=… (vedi scripts/build.sh)"
#endif
#ifndef ATTESA
#define ATTESA 90                          // secondi concessi all'app nuova per partire
#endif
#define CACHE "/var/mobile/Library/Caches/"

static char shortName[64], okPath[256], esitoPath[256], dir[256], prev[300];

// una riga di dpkg-deb -f (campo del pacchetto) o di un comando qualsiasi; "" se niente
static void firstLine(const char *cmd, char *out, size_t n) {
    out[0] = 0;
    FILE *p = popen(cmd, "r");
    if (!p) return;
    if (!fgets(out, (int)n, p)) out[0] = 0;
    pclose(p);
    out[strcspn(out, "\r\n")] = 0;
}

static void esito(const char *fmt, const char *a, const char *b) {
    FILE *f = fopen(esitoPath, "w");
    if (f) { fprintf(f, fmt, a, b); fputc('\n', f); fclose(f); chmod(esitoPath, 0644); }
    printf("esito: "); printf(fmt, a, b); printf("\n"); fflush(stdout);
}

static void riapri(pid_t app) {
    if (app > 1) kill(app, SIGKILL);       // per numero di processo: su iOS i nomi lunghi sono accorciati
    system("/usr/bin/killall " PROC " 2>/dev/null");
    sleep(2);
    system("/bin/su mobile -c '/usr/bin/uiopen " SCHEME "'");
}

// la versione installata diventa un .deb (stessi file, stessi permessi, stessi script): serve per tornare indietro
static int conserva(void) {
    char cmd[2048];
    snprintf(cmd, sizeof cmd,
        "set -e; P=" PKG "; D='%s'; S=\"$D/stage\"; rm -rf \"$S\" \"$D/lista\"; mkdir -p \"$S/DEBIAN\"; chmod 700 \"$D\"\n"
        "dpkg-query -s $P | grep -v -E '^(Status|Installed-Size|Conffiles|Config-Version):' > \"$S/DEBIAN/control\"\n"
        "for s in preinst postinst prerm postrm; do if [ -f /var/lib/dpkg/info/$P.$s ]; then cp -p /var/lib/dpkg/info/$P.$s \"$S/DEBIAN/\"; fi; done\n"
        "dpkg -L $P | while read f; do if [ -e \"$f\" ] && [ ! -d \"$f\" ]; then echo \".$f\"; fi; done > \"$D/lista\"\n"
        "(cd / && tar -cf - -T \"$D/lista\") | (cd \"$S\" && tar -xpf -)\n"
        "dpkg-deb -b \"$S\" \"$D/nuova-copia.deb\" >/dev/null\n"
        "mv -f \"$D/nuova-copia.deb\" '%s'; rm -rf \"$S\" \"$D/lista\"\n", dir, prev);
    return system(cmd);
}

static int partita(const char *ver) {     // l'app nuova ha scritto il file "sono partita" con la sua versione
    char got[64] = {0};
    FILE *f = fopen(okPath, "r");
    if (!f) return 0;
    if (!fgets(got, sizeof got, f)) got[0] = 0;
    fclose(f);
    got[strcspn(got, "\r\n")] = 0;
    return strcmp(got, ver) == 0;
}

int main(void) {
    if (setgid(0) != 0 || setuid(0) != 0) { fprintf(stderr, "non posso diventare root\n"); return 1; }
    static char *vuoto[] = { NULL }; extern char **environ; environ = vuoto;     // ambiente ripulito
    setenv("PATH", "/usr/bin:/bin:/usr/sbin:/sbin", 1);
    const char *dot = strrchr(PKG, '.');
    snprintf(shortName, sizeof shortName, "%s", dot ? dot + 1 : PKG);
    snprintf(okPath, sizeof okPath, CACHE "similfranz-avvio-%s.ok", shortName);
    snprintf(esitoPath, sizeof esitoPath, CACHE "similfranz-esito-%s.txt", shortName);
    snprintf(dir, sizeof dir, "/var/lib/similfranz/%s", shortName);
    snprintf(prev, sizeof prev, "%s/precedente.deb", dir);

    struct stat st;
    if (lstat(DEB, &st) != 0 || !S_ISREG(st.st_mode) || st.st_size > 64 * 1024 * 1024) { fprintf(stderr, "pacchetto assente\n"); return 2; }
    char name[128], arch[64], ver[64], old[64];
    firstLine("/usr/bin/dpkg-deb -f '" DEB "' Package", name, sizeof name);
    if (strcmp(name, PKG) != 0) { fprintf(stderr, "pacchetto non valido: %s\n", name); unlink(DEB); return 4; }
    firstLine("/usr/bin/dpkg-deb -f '" DEB "' Architecture", arch, sizeof arch);
    if (strcmp(arch, "iphoneos-arm") != 0) { fprintf(stderr, "architettura non valida: %s\n", arch); unlink(DEB); return 4; }
    firstLine("/usr/bin/dpkg-deb -f '" DEB "' Version", ver, sizeof ver);
    if (!ver[0] || strchr(ver, '\'')) { unlink(DEB); return 4; }
    firstLine("/usr/bin/dpkg-query -W -f='${Version}' " PKG " 2>/dev/null", old, sizeof old);

    pid_t app = getppid();                // l'app che ci ha chiamato: va chiusa e riaperta dopo l'installazione
    pid_t pid = fork();
    if (pid < 0) return 5;
    if (pid > 0) return 0;                // l'app riceve subito la risposta
    setsid();
    int fd = open(LOG, O_WRONLY | O_CREAT | O_TRUNC, 0644);
    if (fd >= 0) { dup2(fd, 1); dup2(fd, 2); close(fd); }
    printf("aggiornamento %s: %s -> %s\n", PKG, old[0] ? old : "?", ver); fflush(stdout);
    sleep(2);                             // tempo per la risposta (HTTP o collegamento diretto) e per l'avviso nell'app

    mkdir("/var/lib/similfranz", 0755);
    mkdir(dir, 0700);
    int havePrev = 0;
    if (old[0]) {
        int rc = conserva();
        havePrev = rc == 0 && access(prev, R_OK) == 0;
        printf("copia della %s: %s\n", old, havePrev ? "conservata" : "NON riuscita (niente ritorno indietro)"); fflush(stdout);
    }
    unlink(okPath);
    int rc = system("/usr/bin/dpkg -i '" DEB "'");
    printf("dpkg: %d\n", rc); fflush(stdout);
    unlink(DEB);
    if (rc != 0) {
        if (havePrev) { char c[400]; snprintf(c, sizeof c, "/usr/bin/dpkg -i '%s'", prev); printf("ripristino: %d\n", system(c)); }
        esito("non riuscito: installazione della %s fallita, resta la %s", ver, old[0] ? old : "versione di prima");
        riapri(app);
        return 0;
    }
    riapri(app);
    for (int t = 0; t < ATTESA; t += 2) {
        if (partita(ver)) { esito("ok: installata la %s (prima %s)", ver, old[0] ? old : "?"); return 0; }
        if (t > 0 && t % 20 == 0) system("/bin/su mobile -c '/usr/bin/uiopen " SCHEME "'");   // schermo appena sbloccato, app non in primo piano…
        sleep(2);
    }
    if (partita(ver)) { esito("ok: installata la %s (prima %s)", ver, old[0] ? old : "?"); return 0; }
    if (!havePrev) { esito("attenzione: la %s non ha confermato l'avvio e non c'è una copia della %s", ver, old[0] ? old : "versione di prima"); return 0; }
    printf("la %s non si è avviata entro %d s: torno alla %s\n", ver, ATTESA, old); fflush(stdout);
    char c[400]; snprintf(c, sizeof c, "/usr/bin/dpkg -i '%s'", prev);
    printf("ripristino: %d\n", system(c)); fflush(stdout);
    esito("ripristinata la %s: la %s non si avviava", old, ver);
    riapri(0);
    return 0;
}
