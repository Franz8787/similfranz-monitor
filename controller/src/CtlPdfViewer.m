// similFranz Controller — visore dei PDF di Storia Sim (UIWebView, iOS 9) con «Condividi» (AirDrop, Mail, Stampa…) e
// la cartella Storia Sim (elenco dei PDF da aprire, condividere, eliminare). Al posto di StoriaSimActivity (Android).
#import "CtlPdfViewer.h"
#import "CtlStoria.h"
#import "CtlUI.h"

@interface CtlPdfViewer () <UIWebViewDelegate>
@end

@implementation CtlPdfViewer {
    NSString *_path;
    UIWebView *_web; UILabel *_status;
    CtlScrollView *_list; NSString *_armed; double _armedUntil;
}
- (instancetype)initWithPath:(NSString *)path { if ((self = [super initWithNibName:nil bundle:nil])) _path = [path copy]; return self; }
- (BOOL)prefersStatusBarHidden { return YES; }
- (UIInterfaceOrientationMask)supportedInterfaceOrientations { return UIInterfaceOrientationMaskLandscape; }

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = CTL_BG;
    CGFloat W = CTL_W, H = CTL_H;
    __weak CtlPdfViewer *me = self;
    CtlButton *close = [CtlButton buttonWithTitle:@"Chiudi" style:CtlButtonQuiet color:nil frame:CGRectMake(16, 12, 110, 44) target:nil action:nil];
    close.maxLines = 1; close.accessibilityIdentifier = @"pdf.close"; close.onTap = ^{ [me dismissViewControllerAnimated:YES completion:nil]; };
    [self.view addSubview:close];
    NSString *t = _path ? [_path.lastPathComponent stringByDeletingPathExtension] : @"Storia Sim · PDF salvati su questo iPad";
    UILabel *tl = CtlLabel(CGRectMake(142, 12, W - 142 - 16 - 180 - 16, 44), t, 20, YES, CTL_INK); tl.adjustsFontSizeToFitWidth = YES; tl.minimumScaleFactor = 0.6;
    [self.view addSubview:tl];
    _status = CtlLabel(CGRectMake(142, 52, W - 142 - 16 - 180 - 16, 16), @"", 11, NO, CTL_INK3); [self.view addSubview:_status];
    if (_path) {
        CtlButton *share = [CtlButton buttonWithTitle:@"Condividi" style:CtlButtonFilled color:CTL_TINT frame:CGRectMake(W - 16 - 180, 12, 180, 44) target:nil action:nil];
        share.maxLines = 1; [share setIcon:@"share" above:NO]; share.accessibilityIdentifier = @"pdf.share";
        __weak CtlButton *wb = share;
        NSString *path = _path; share.onTap = ^{ [me share:path from:wb]; };
        [self.view addSubview:share];
        _web = [[UIWebView alloc] initWithFrame:CGRectMake(16, 72, W - 32, H - 72 - 16)];
        _web.scalesPageToFit = YES; _web.backgroundColor = CTL_CARD; _web.opaque = NO; _web.delegate = self; _web.layer.cornerRadius = 10; _web.clipsToBounds = YES;
        _web.accessibilityIdentifier = @"pdf.web";
        [self.view addSubview:_web];
        if ([[NSFileManager defaultManager] fileExistsAtPath:_path]) [_web loadRequest:[NSURLRequest requestWithURL:[NSURL fileURLWithPath:_path]]];
        else _status.text = @"PDF non trovato";
    } else {
        UIView *card = CtlCard(CGRectMake(16, 72, W - 32, H - 72 - 16)); card.clipsToBounds = YES; [self.view addSubview:card];
        _list = [[CtlScrollView alloc] initWithFrame:card.bounds]; _list.indicatorStyle = CTL_SCROLL_IND; _list.accessibilityIdentifier = @"pdf.list";
        [card addSubview:_list];
        [self buildList];
    }
}
- (void)webView:(UIWebView *)webView didFailLoadWithError:(NSError *)error { _status.text = [@"PDF non aperto: " stringByAppendingString:error.localizedDescription ?: @""]; }

- (void)share:(NSString *)path from:(UIView *)src {
    if (!path) return;
    UIActivityViewController *a = [[UIActivityViewController alloc] initWithActivityItems:@[[NSURL fileURLWithPath:path]] applicationActivities:nil];
    a.modalPresentationStyle = UIModalPresentationPopover;
    a.popoverPresentationController.sourceView = src;
    a.popoverPresentationController.sourceRect = src.bounds;
    [self presentViewController:a animated:YES completion:nil];
}

- (NSArray<NSString *> *)pdfs {
    NSString *dir = CtlStoriaPdfDir();
    NSMutableArray *o = [NSMutableArray array];
    for (NSString *f in [[NSFileManager defaultManager] contentsOfDirectoryAtPath:dir error:NULL]) if ([f.lowercaseString hasSuffix:@".pdf"] && ![f hasPrefix:@"."]) [o addObject:[dir stringByAppendingPathComponent:f]];
    [o sortUsingComparator:^NSComparisonResult(NSString *a, NSString *b) { return [b.lastPathComponent compare:a.lastPathComponent]; }];      // nome = data: più recenti prima
    return o;
}
- (void)buildList {
    CGPoint keep = _list.contentOffset;
    for (UIView *v in [_list.subviews copy]) [v removeFromSuperview];
    CGFloat W = _list.bounds.size.width, y = 10;
    NSArray *files = [self pdfs];
    __weak CtlPdfViewer *me = self;
    if (!files.count) {
        UILabel *l = CtlLabel(CGRectMake(24, 24, W - 48, 120), @"Nessun PDF salvato.\n\nA fine simulazione: FINE SCENARIO → piano di debriefing → «Chiudi» → «Salva in Storia Sim».", 15, NO, CTL_INK2);
        l.numberOfLines = 0; [_list addSubview:l]; y = 150;
    }
    NSInteger i = 0;
    for (NSString *p in files) {
        UIView *row = [[UIView alloc] initWithFrame:CGRectMake(10, y, W - 20, 60)]; row.backgroundColor = CTL_CARD2; row.layer.cornerRadius = 9; [_list addSubview:row];
        UIImageView *ic = [[UIImageView alloc] initWithImage:CtlIcon(@"doc", 26, CTL_INK2)]; ic.frame = CGRectMake(12, 17, 26, 26); [row addSubview:ic];
        NSDictionary *at = [[NSFileManager defaultManager] attributesOfItemAtPath:p error:NULL];
        UILabel *n = CtlLabel(CGRectMake(48, 8, W - 20 - 48 - 3 * 128 - 30, 24), [p.lastPathComponent stringByDeletingPathExtension], 15, YES, CTL_INK);
        n.adjustsFontSizeToFitWidth = YES; n.minimumScaleFactor = 0.7; [row addSubview:n];
        [row addSubview:CtlLabel(CGRectMake(48, 32, 300, 18), [NSString stringWithFormat:@"%.0f kB", [at[NSFileSize] doubleValue] / 1024.0], 12, NO, CTL_INK3)];
        CGFloat bx = W - 20 - 3 * 128 - 10;
        CtlButton *open = [CtlButton buttonWithTitle:@"Apri" style:CtlButtonTinted color:CTL_TINT frame:CGRectMake(bx, 8, 120, 44) target:nil action:nil];
        open.maxLines = 1; open.accessibilityIdentifier = [NSString stringWithFormat:@"pdf.open.%ld", (long)i];
        open.onTap = ^{ CtlPdfViewer *v = [[CtlPdfViewer alloc] initWithPath:p]; [me presentViewController:v animated:YES completion:nil]; };
        [row addSubview:open];
        CtlButton *sh = [CtlButton buttonWithTitle:@"Condividi" style:CtlButtonQuiet color:nil frame:CGRectMake(bx + 128, 8, 120, 44) target:nil action:nil];
        sh.maxLines = 1; sh.accessibilityIdentifier = [NSString stringWithFormat:@"pdf.share.%ld", (long)i];
        __weak CtlButton *ws = sh; sh.onTap = ^{ [me share:p from:ws]; };
        [row addSubview:sh];
        BOOL armed = [_armed isEqualToString:p] && CACurrentMediaTime() < _armedUntil;
        CtlButton *del = [CtlButton buttonWithTitle:armed ? @"Tocca di nuovo" : @"Elimina" style:armed ? CtlButtonFilled : CtlButtonTinted color:CTL_RED frame:CGRectMake(bx + 256, 8, 120, 44) target:nil action:nil];
        del.maxLines = 1; del.accessibilityIdentifier = [NSString stringWithFormat:@"pdf.delete.%ld", (long)i];
        del.onTap = ^{ [me deleteTapped:p]; };
        [row addSubview:del];
        y += 68; i++;
    }
    UILabel *note = CtlLabel(CGRectMake(16, y + 4, W - 32, 34), @"Qui c'è solo il PDF. Eliminare un PDF non toglie la simulazione da Storia Sim: si ricrea aprendola dall'elenco Storia Sim.", 11.5, NO, CTL_INK3);
    note.numberOfLines = 2; [_list addSubview:note];
    _list.contentSize = CGSizeMake(W, y + 44);
    _list.contentOffset = CGPointMake(0, MIN(keep.y, MAX(0, y + 44 - _list.bounds.size.height)));
}
- (void)deleteTapped:(NSString *)p {
    if ([_armed isEqualToString:p] && CACurrentMediaTime() < _armedUntil) {
        _armed = nil; [[NSFileManager defaultManager] removeItemAtPath:p error:NULL];
        _status.text = @"PDF eliminato"; [self buildList]; return;
    }
    _armed = p; _armedUntil = CACurrentMediaTime() + 3; [self buildList];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(3.1 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ if ([self->_armed isEqualToString:p]) { self->_armed = nil; [self buildList]; } });
}
@end
