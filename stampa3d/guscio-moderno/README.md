# Il guscio moderno

Il secondo guscio del monitor similFranz per iPad mini® di 1ª generazione. Ha la stessa linea del guscio del monitor
per Android: scocca a cuneo, maniglia, sportello sul dorso, due tasche laterali rigide aperte in alto, come
un organizer, e una tasca posteriore a due vani. Il caricabatterie si attacca da fuori, sul fianco destro, senza
cavi dentro il guscio. Il guscio precedente resta disponibile in [`../stl/`](../stl/), con la sua guida
[`docs/04-guscio.md`](../../docs/04-guscio.md).

<p align="center">
  <img src="../../docs/img/guscio_moderno_01_eroe.jpg" width="90%" alt="Render del guscio moderno di tre quarti: scocca grigia, cornice, maniglia e tasche nere, schermo acceso con le tracce del monitor, etichette ECG, SpO2 e NIBP sulle tasche">
</p>

<p align="center"><img src="../../docs/img/foto_guscio_moderno_fronte.jpg" width="90%" alt="Foto del guscio moderno stampato: cornice nera con targhetta, etichetta rossa di scarica sul tasto Home, maniglia nera, scocca grigio chiaro, tasche nere con le etichette NIBP, ECG e SpO2"></p>

<p align="center"><a href="../../docs/img/guscio_moderno_esploso.mp4"><img src="../../docs/img/guscio_moderno_esploso_poster.jpg" width="70%" alt="Montaggio esploso animato del guscio moderno (tocca per il video)"></a><br><sub>Il montaggio esploso: tocca l'immagine per il video.</sub></p>

<p align="center">
  <img src="../../docs/img/guscio_moderno_02_retro.jpg" width="49%" alt="Render del retro: sportello sul dorso, tasca posteriore con la fessura per la busta delle piastre e il vano cavi con lo sportello, tasche laterali">
  <img src="../../docs/img/guscio_moderno_05_tasche_cavi.jpg" width="49%" alt="Render delle tasche con i cavi: il cavo ECG e il sensore SpO2 escono dalla tasca destra, il tubo del bracciale dalla tasca sinistra">
</p>

<p align="center">
  <img src="../../docs/img/foto_guscio_moderno_retro.jpg" width="49%" alt="Foto del retro: tasca posteriore con la fessura per la busta delle piastre e il vano cavi, tasche laterali">
  <img src="../../docs/img/foto_guscio_moderno_tasche.jpg" width="40%" alt="Foto della tasca laterale con il cavo ECG arrotolato">
</p>

<p align="center">
  <img src="../../docs/img/guscio_moderno_04_scarica_targhetta.jpg" width="49%" alt="Render ravvicinato: il contorno rosso con il fulmine attorno al tasto Home e la targhetta similFranz MONITOR sotto lo schermo">
  <img src="../../docs/img/guscio_moderno_03_lato.jpg" width="49%" alt="Render di lato: lo schermo inclinato, la maniglia e la tasca laterale destra che gira attorno al dorso">
</p>

<p align="center"><img src="../../docs/img/foto_guscio_moderno_dettaglio.jpg" width="50%" alt="Foto: l'etichetta rossa con il fulmine sopra il tasto Home"></p>

L'etichetta rossa sopra il tasto Home non è solo un segno: con il modulo del monitor (nel pacchetto, serve Cydia
Substrate, vedi [installazione](../../docs/02-installazione.md)) il tasto Home diventa il **tasto SCARICA**.

<sub>Foto del guscio stampato e render del modello 3D.</sub>

## Misure

| | mm |
|---|---|
| Montato, con tasche e maniglia | 330 × 179 × 196 (larghezza × profondità × altezza) |
| Pezzo più grande sul piatto | scocca, 218 × 164 × 108 |
| Peso, con l'iPad e le tasche vuote | circa 1,3 kg |

Serve un piatto di stampa da almeno 220 × 220 mm.

## I pezzi

Gli STL in [`stl/`](stl/) sono già orientati per la stampa. Colori consigliati: scocca grigia, tutto il resto nero.
Etichette, contorno e targhetta sono pezzi piccoli che entrano a filo in un incasso profondo 0,6 mm.

| File (`stl/`) | Pezzo | Materiale | Ugello e strato | Supporti | Tempo e peso, circa |
|---|---|---|---|---|---|
| `monitor2_scocca_v3.stl` | scocca, col dorso sul piatto | PETG grigio | 0,6 · 0,30 mm, 4 pareti, riempimento giroide 15 %, tesa da 5 mm | solo 2 blocchetti da 3 mm sotto i ponticelli dei magneti, dentro gli scassi dello sportello | 8 h 30 · 322 g |
| `monitor2_cornice_v2.stl` | cornice frontale, a faccia in giù | PETG nero | 0,6 · 0,20 mm, 4 pareti, tesa (oppure 0,4 · 0,20 mm, 6 pareti) | dipinti solo sotto i due fermi a L e nell'incasso della targhetta | 3 h · 85 g |
| `monitor2_sportello_v3.stl` | sportello della scocca | PETG nero | 0,4 o 0,6 · 0,20 mm | nessuno | 1 h 30 · 35 g |
| `monitor2_maniglia_v1.stl` | maniglia | PETG nero | 0,6 · 0,30 mm | nessuno | 2 h · 58 g |
| `monitor2_tasca_posteriore_v2.stl` | tasca posteriore a due vani | PETG nero | 0,6 · 0,30 mm | nessuno | 8 h · 225 g |
| `monitor2_sportello_tasca_v2.stl` | sportello della tasca posteriore | PETG nero | 0,6 · 0,30 mm | nessuno | 1 h · 27 g |
| `monitor2_tasca_dx_v3.stl` | tasca destra, due vani (ECG, SpO2) | PETG nero | 0,6 · 0,30 mm, in piedi sul fondo | nessuno | 6 h 50 · 200 g |
| `monitor2_tasca_sx_v2.stl` | tasca sinistra, un vano (NIBP) | PETG nero | 0,6 · 0,30 mm, in piedi sul fondo | nessuno | 5 h 40 · 155 g |
| `monitor2_targhetta_v1.stl` | targhetta «similFranz MONITOR», scritta traforata | PLA bianco | 0,2 · 0,10 mm | nessuno | 15 min |
| `monitor2_contorno_scarica_v1.stl` | contorno del tasto Home, con il fulmine | PLA rosso | 0,2 · 0,10 mm | nessuno | 10 min |
| `monitor2_etichetta_ECG_v1.stl` | etichetta ECG | PLA verde | 0,2 · 0,10 mm | nessuno | 10 min |
| `monitor2_etichetta_SpO2_v1.stl` | etichetta SpO2 | PLA azzurro | 0,2 · 0,10 mm | nessuno | 10 min |
| `monitor2_etichetta_NIBP_v1.stl` | etichetta NIBP | PLA bianco | 0,2 · 0,10 mm | nessuno | 10 min |
| `piedino_TPU_d10_v1.stl` | piedino Ø 10,1 × 2,5 (ne servono 6) | TPU 95A nero | 0,6 · 0,20 mm, pieno | nessuno | pochi minuti |

Le scritte di targhetta ed etichette sono tagliate passanti: sotto si vede il pezzo nero.
Etichette, contorno e targhetta sono già specchiati: la faccia a vista va sul piatto.

**PETG.** 240 °C, piatto a 75 °C, ritrazione 1,2 mm, portata massima 12 mm³/s. Asciuga la bobina prima di stampare la
scocca. Il prototipo è stato stampato su una stampante a piatto da 256 mm con i profili generici per il PETG:
adatta temperature e portata al tuo filamento.

**Prima della scocca, se vuoi.** La cerniera e le sedi dei magneti sono la parte più delicata: stampa prima una fetta
del dorso e prova lo sportello. Il tempo della scocca intera lo decide la portata del filamento, non le velocità.

## La minuteria

| Quantità | Che cosa | Dove |
|---|---|---|
| 20 | **inserti filettati a caldo M3 × 5 × 5 mm** (sede Ø 4,3) | 4 nelle colonne della scocca, 4 nelle gambe della maniglia, 4 nella tasca posteriore, 4 in ogni tasca laterale |
| 4 | viti M3 × 16 a testa svasata | cornice sulla scocca, da davanti |
| 4 | viti M3 × 12 | maniglia, da dentro la scocca |
| 12 | viti M3 × 8 | tasche, da dentro la scocca (per le laterali serve una chiave a L) |
| 8 | magneti Ø 5 × 2 mm | 2 + 2 sullo sportello della scocca, 2 + 2 sullo sportello della tasca posteriore |
| 6 pezzi | filo di ferro Ø 1 mm: 2 da 30 mm, con 5 mm piegati a L, e 4 da 28 mm | cerniere dello sportello della scocca (2) e dello sportello della tasca (4) |
| 6 | piedini in TPU stampati | 4 sotto la scocca, 2 sotto la tasca posteriore |
| 6 | feltrini adesivi da 1 mm | sugli appoggi che tengono l'iPad® |

I fori passanti per le viti M3 sono Ø 3,6 mm: restano larghi anche se il pezzo si stringe raffreddando.

## Monta

<!-- FOTO: gli inserti a caldo posati nelle colonne della scocca, con il saldatore. File: docs/img/foto_guscio_moderno_inserti.jpg -->

1. **Inserti a caldo.** Saldatore a 230–240 °C (PETG). Posa gli inserti M3 × 5 × 5 nella scocca, nelle gambe della
   maniglia, nella tasca posteriore e nelle due tasche laterali, dalla faccia che va contro la scocca. Lasciali
   scendere col loro peso fino a filo, senza spingere.
2. **Maniglia.** Le gambe entrano 2 mm negli scassi del cielo della scocca: 4 viti M3 × 12 da dentro.
3. **Tasche.** Tasca posteriore e tasche laterali con le viti M3 × 8 da dentro la scocca, passando dal davanti
   aperto. Va fatto prima di chiudere la cornice.
4. **Sportello della scocca.** Appoggialo nella sua apertura: il bordo smussato lo centra da solo. Dallo scasso
   centrale della cerniera infila un filo da 30 mm, con la coda a L nel canale, e fallo scorrere verso il fianco
   sotto il ponticello e dentro la nocca. Uguale dall'altra parte.
5. **Sportello della tasca posteriore.** A sportello aperto appoggia un pezzo di filo da 28 mm nello scasso di ogni
   nocca e spingilo nella nocca dello sportello accanto; la coda resta nello scasso e si riprende con una pinzetta.
6. **Magneti.** Incolla prima quelli del corpo, poi i loro compagni, controllando che si attraggano. Una goccia di
   colla cianoacrilica.
7. **Etichette, contorno e targhetta.** Una goccia di colla sul fondo di ogni incasso: ECG verde e SpO2 azzurra sulla
   tasca destra, NIBP bianca sulla sinistra, contorno rosso sopra il tasto Home, targhetta sotto lo schermo.
8. **Piedini e feltrini.** I piedini entrano a pressione nelle sedi sotto la scocca e sotto la tasca posteriore;
   i feltrini sugli appoggi interni che tengono l'iPad.
9. **iPad e cornice.** iPad sotto i due fermi a L, tasto Home a destra, poi la cornice e le 4 viti M3 × 16 da davanti.

<!-- FOTO: il guscio aperto durante il montaggio, iPad nella cornice. File: docs/img/foto_guscio_moderno_montaggio.jpg -->

## Che cosa ci sta

| Vano | Misure utili (mm) | Pensato per |
|---|---|---|
| tasca destra, due vani | 30 + 30 di larghezza, alta 137 lungo il monitor | cavo ECG nel vano interno, sensore SpO2 in quello esterno; un passaggio cavi nel divisorio |
| tasca sinistra | 52,6 di larghezza | bracciale NIBP piegato piatto (arrotolato non entra) |
| tasca posteriore, fessura | 15 × 185 × 81, aperta in alto | busta delle piastre, in piedi |
| tasca posteriore, vano cavi | 38 × 185 × 82, con sportello | cavo delle piastre e altri cavi |

Il caricabatterie si collega da fuori: sul fianco destro della cornice c'è una finestra davanti alla presa Lightning™,
per una spina con il corpo fino a 12,5 × 7 mm. Sul fianco sinistro un'asola lascia scoperti la fotocamera frontale
e il sensore di luminosità.

## Licenza e responsabilità

Modelli 3D © 2026 ilFranz, con licenza [CC BY-NC 4.0](../LICENSE): puoi stamparli, modificarli e condividerli
citando l'autore, non venderli.

Solo per la simulazione sanitaria: il monitor similFranz non è un dispositivo medico, non misura e non eroga nulla,
mai su persone. Stampa e montaggio sono sotto la responsabilità di chi li esegue; i file sono forniti «così come
sono», senza garanzie di alcun tipo. Inserti a caldo e saldatore scottano: lavora su un piano che non teme il calore.

Progetto indipendente, non affiliato né approvato dai titolari dei marchi citati. Apple®, iPad® e iPad mini® sono
marchi di Apple Inc., registrati negli Stati Uniti e in altri Paesi; Lightning™ è un marchio di Apple Inc.
