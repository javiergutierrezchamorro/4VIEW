;------------------------------------------------------------------------------
; 4VIEW 3.76 - Turbo Vision style text viewer for DOS (ASMC)
;
; 3.78 TWO-PHASE SPILL + COPY SPEEDUP (the report: "va un poco lenta",
;   and the copy ran over a black screen): StdinSpillStart names+creates
;   4VIEWnnn.TMP at boot (one AH=3Ch) and StdinSpillCopy - called from
;   Init's file block AFTER the chrome painted - drains the pipe into
;   it, so the user sees the blue window + blinking "Loading STDIN..."
;   while the copy runs. The transfer packs BUFSZ with repeated reads
;   before ONE write (real DOS pipes chunk at ~512 bytes: the old loop
;   paid a write per chunk). smartpp P4/P8 applied: RingInit's /16 is
;   shr ax,4 in USE386 (the 8086 build keeps its four shifts), and
;   FillStdin's or al,al is test al,al. 3.78 FIX (deferred-copy ES
;   trap): Copy's fName copy stored through ES:DI while the chrome
;   painters had left ES=vSeg - the name landed in video RAM and the
;   title showed BSS junk. @@rok re-earns ES=DS first.
;   The 386-side merges of the
;   report (shr bx,4 / shl ax,4) were already in place from 3.58/3.76b.
; 3.77 STDIN SPILL TO TEMP FILE - the ring's scrollback limit, removed:
;   - FIXED (the report: "TYPE 4VIEW.ASM | 4VIEW.COM reaches the end
;     (13000 lines) but scrolling up stops at ~11000"): a pipe cannot
;     be seeked, so the 3.76 ring was the ONLY scrollback - and its
;     2048 slots hold 2048 lines; everything above the window's entry
;     point is gone forever (the near fallback: 64). StdinSpill (Init,
;     top) now COPIES the whole pipe ONCE to 4VIEWnnn.TMP in the CWD
;     (AH=3Ch create; the name carries AH=2Ch's hundredths so two
;     concurrent pipes rarely share it; blocks ride bBuf, 12 KiB per
;     DOS call), closes it, reopens it read-only into hFile, and flips
;     isFile=1: the session becomes a plain FILE session - End, Home,
;     Goto, search and the position gauge work over the ENTIRE stream,
;     any size, exactly as a named file. fName gets the temp's own
;     name (title/status show 4VIEWnnn.TMP). Done unlinks it after
;     closing the read handle (spillDel=1 marks it ours). ANY failure
;     (create/write/reopen: full disk, read-only CWD) leaves isFile=0
;     and arms the 3.76 ring - the old streamed behavior, never worse.
; 3.76 STDIN SCROLLBACK RING + the 231-class STDIN gates it flushed out:
;   - FIXED (the report: "scrolled to the end, only ~3 pages of Up"):
;     the STDIN ring was the near vCache's RSLOTS (64) slots - the 64K
;     COM segment cannot grow it (3.17: 96 slots already collided with
;     the 50-row buffers). A COM owns EVERY paragraph DOS mapped it,
;     though: the MCB chain runs from the PSP to the segment at
;     PSP:[2], so the memory past the first 64 KiB is ours and nothing
;     else can claim it. RingInit (STDIN boot) puts the ring there:
;     ringSeg = DS+1000h, ringN = the largest power of two of 256-byte
;     slots that fits (cap 2048: the slot address is the 16-bit ADD
;     ringSeg + slot*16 and an ADD wraps - the top slot must satisfy
;     DS+1000h+(ringN-1)*16 <= 0FFFFh, guarded at DS <= 700Fh; 2048
;     slots = 512 KiB = 89 pages at 80x25, 42 at 50 rows). Low-memory blocks
;     (LOADFIX-style) fall back to the NEAR ring addressed as its own
;     paragraph (RingInit rounds vCache's paragraph index at runtime -
;     the assembly-time pad hit ASMC's A2026): 3.75's exact 64
;     lines, no behavior change. Slots are addressed ringSeg +
;     slot*16:0 (slot*256 bytes is always paragraph aligned), so
;     RingRd/RingWr ship every painted/parsed row through lBuf - the
;     painters keep their DS:SI contract, RdLine keeps its near store
;     target. The far block is NOT cleared (DOS hands it over as-is),
;     so RingPaint blank-guards rows at/past totLines and FillStdin
;     now grows totLines per line read (a slot is only read after the
;     line that owns it was parsed into it - exactly what the cleared
;     near ring produced, but without the 64 KiB startup clear).
;     3.76c FIX (the "DIR | 4VIEW.COM paints nothing" report): FillStdin
;     and ScrDn wrote line j into slot j-1 while RingPaint read line j
;     from slot j - every view shifted up one line with the bottom row
;     on an unwritten slot. Both writers now advance rIdx BEFORE the
;     RingWr call, so line j lands in slot j mod ringN exactly as the
;     painter reads it (slot 0 stays unused until the ring wraps).
;     3.76c FIX 2 (curLine stayed 0 after the boot fill): the first
;     paint walked slots 0..N (slot 0 never written) - the top row
;     blanked and every row showed the line one above its number.
;     FillStdin now SET32 curLine,1,0 on exit: the view top is line 1.
;     3.76c FIX 3 (THE empty content window, both builds): RingPaint's
;     STDIN loop called WrCntRow right after RingRd, but RingRd CLOBBERS
;     DI (its REP MOVSW ends at lBuf+256) - every content row painted
;     at B800:48AC, past the 4 KiB text page, so the window stayed
;     blank while title/frame/bar/status showed. The loop now reloads
;     DI=BP (the row base) before WrCntRow, as DrwUp1/DrwDn1 always
;     did. Verified running under emulation: rows 1..23 show lines
;     1..23 in order.
;     Verified running under a real ASMC build: the first view shows
;     lines 1..N in order.
;   - FIXED (Goto on a piped STDIN, fix 231's class): case 22h ran the
;     WalkMax walk on a pipe - reading through RdLine CONSUMES the
;     stream, so G desynced ring and frontier from curLine (every
;     later Down showed the wrong text). The arm is isFile-gated like
;     the bookmarks (231); STDIN answers AL=0, no prompt.
;   - FIXED (wrap toggle on a piped STDIN): the W handler reset
;     curLine=0 while the ring only holds the LAST ringN lines - rows
;     painted overwritten-slot garbage until the frontier. STDIN now
;     lands on the oldest KEPT line (totLines-ringN, the Home idiom);
;     the file branch still recounts from BOF.
;   - FIXED (empty pipe): FillStdin marks eofSeen when the boot read
;     proves EOF - the status showed the honest "Line 1/0 100%"
;     instead of the curLine+linesVis estimate forever.
;   - STALE COMMENTS: "46-slot ring"/"mod 46" leftovers in ScrUp,
;     ScrDn, DrwDn1 and Main's header (the 2.x ring size; 64 since
;     3.17, ringN runtime since 3.76); ringN's data comment.
;   - CLEANUP: stamp <4VIEW376>, VMIN=76.
;
; 3.75 MECHANICAL AUDIT (symbols / blocks / reachability), one change:
;   - AUDIT: all 56 procs have >= 1 call; every data label, equate and
;     macro is referenced; 0 unused @@ labels; every @F has a following
;     @@:; .if/.endif, if/endif, .while/.endw, proc/endp, macro/endm all
;     balanced; no unreachable code after jmp/ret (the one .case hit is
;     a dispatch arm); no write-only state beyond the documented pads.
;   - DEAD STORE: DoSearch re-set wDest at @@done and @@abort - dead,
;     the entry store holds for the whole proc (RdLine only reads wDest;
;     nothing in the scan path writes it; every later RdLine caller
;     re-sets it). -6 bytes, both builds, zero behavior change.
;   - COSMETIC: the header banner still said "4VIEW 3.71" (stale since
;     the 3.72..3.74 comment-only rounds).
;   - CLEANUP: stamp <4VIEW375>, VMIN=75.
;
; 3.74 FULL AUDIT after 3.73 typematic removal:
;   - AUDIT: every proc/macro still referenced; state block fully live
;     except intentional pads (ZPAD/BSSPAD/svSpare/FILEEND/BMEMTOP).
;     No leftover svType/svTyp/kb*/KQ_/Kb* symbols in code.
;     .if/.endif depth balanced; Done ring-flush + ^C/Break restore intact;
;     Main has no KbSetup call; data alignment after removed vars still even.
;   - NO NEW BUGS in navigation, ring/cache, RdLine/SeekSoft, paint paths,
;     Init geometry, search, hex, or mouse after the 3.73 deletion.
;   - DEAD CODE: none beyond the documented pads. idleCnt remains a 1-byte
;     pad only (retired 3.42). svSpare keeps the byte group even.
;   - SIMPLIFY: keyboard path is now the minimal correct form (direct BIOS
;     ring + HLT idle + exit flush). No further safe simplification without
;     changing behaviour.
;   - PERF: no hot-path changes; 8086/386 already use the measured idioms
;     (SWAR/pair scanners, dword forms on -3, LOOP vs DEC/JNZ split, etc.).
;   - CLEANUP: stamp <4VIEW374>, VMIN=74.
;
; 3.73 KEYBOARD SIMPLIFICATION: removed all typematic rate reprogramming
;   (KbSetup / KbQuiet / KbSet / KbHook + svTyp / svType / kbOld / kbCnt).
;   The viewer no longer calls INT 16h AH=03h. Keyboard path is only the
;   direct BIOS ring (KeyAvail / ReadKey / EatEsc), HLT idle in Main, and
;   the exit ring flush + ^C / Break latch restore. No startup quiet wait,
;   no large-file race, no exit rate restore. Remaining keyboard code is
;   already optimal for both 8086 and 386; dead state and comments dropped.
;
; 3.71 FULL PASS over the 3.70 source (fix errors / simplify / dead code /
; performance), four changes, all verified against both builds:
;   - Done sized its exit silence wait to the USER'S pair (svTyp) even
;     though the wait only runs when the speed-up LANDED: svType=1 is
;     positive proof the keyboard sits at the fast 250 ms / 30 cps pair
;     at exit (the only pair that can still send there), so Done now
;     hands KbQuiet 0300h - B=6 ticks (~330 ms), the exact 3.68 window,
;     instead of the user pair's B=6..21 (up to ~1.15 s on a BH=3
;     setup). Perceived exit latency drops by 275..820 ms on every AT+
;     exit that restores the rate; the svType=0 path never waits (no
;     restore send exists to protect) and is untouched. KbSetup already
;     passed the ACTIVE pair (its own 3.70 contract) and is untouched.
;   - DrwSt's `uses` listed CX but the body never touches it: every
;     status repaint paid one dead push/pop. CX dropped (all five call
;     sites re-derive their registers across the call).
;   - HexDraw's `uses` listed AX BX CX DX SI DI but the body only uses
;     BP (the loop counter HexRow preserves): six dead push/pop pairs
;     per full hex repaint. The header contract is updated; Draw (the
;     only caller) keeps no registers across the call, and BP stays
;     saved for the Draw chain's BP discipline.
;   - RingPaint's wrap-limit pair was a CONVERSION CANDIDATE and the
;     audit REJECTED it: smart.inc's movzx loads but never SHIFTS, so
;     "movzx ax, ringN" drops the *256 (SLOTSZ), and "movzx + shl ax,8"
;     re-expands the shl ax,8 chain on the 8086 - fix 95's exact
;     regression. fix 95/157's split (AH trick on -0, native imm8 shift
;     on -3) is per-build-optimal, NOT an encapsulated pattern. The
;     block stands, now with a note that documents the trap for the
;     next sweep (the 3.62/3.63 smart.inc passes had classified it as
;     "kept hand-written" for the same reason).
;   - AUDIT: conditional-assembly + HLL nesting re-walked clean; a new
;     CFG stack-depth walk (every label reached with ONE depth on every
;     path, both arms of every if USE386 and .if block) reports clean
;     for all 59 procs; the @@ label / jump-target / 8086-illegal-op
;     sweeps are clean; no dead stores; the 3.70 keyboard contract
;     (KbQuiet BP bound, KbSet read-back, Done svTyp/svType gating)
;     re-verified line by line.
;
; 3.70 KEYBOARD STILL SLOW SOMETIMES AFTER EXIT, 386 BUILD ("algunas veces
; al salir, no se restaura la velocidad inicial del teclado, y se queda más
; lento"; the 8086 build is correct): 3.68's silence wait was FIXED-SIZE -
; KQ_MIN=6 ticks since the start, KQ_QUIET=3 since the last IRQ1 - sized to
; the 30 cps / 250 ms pair 4VIEW itself programs. But the pair that is
; active when KbQuiet runs is the USER'S pair (at KbSetup, before the
; speed-up; at Done AGAIN whenever the speed-up set never landed): a held
; key's FIRST repeat arrives up to 1000 ms (BH=3) after its make and the
; repeats can sit 500 ms apart (BL=31 = 2 cps), so the 6/3-tick verdict
; could fire while a repeat was still pending - the probe or the exit
; restore collided with a live transmission, the exact 3.68 race again,
; and the 3.69 read-back could not catch it (the BIOS stores the pair it
; was GIVEN regardless of what the keyboard received, so the proof passes
; while the hardware sits at a junk rate). The fast -3 build reaches
; KbSetup/Done while the launching Enter / the quitting ESC are still
; inside that delay window, so it loses the race; the slow -0 build
; arrives long after (and on a PC/XT the whole feature is off). Fix:
;   - KbQuiet takes the ASSUMED pair in AX (BH=delay 0..3 / BL=rate 0..31,
;     what INT 16h hands back; junk clamped inside) and derives ONE bound
;     B = max((BH+1)*5+1, 10 when BL >= 11h) ticks (6..21). BOTH its
;     checks (B ticks since the last IRQ1 AND B ticks since the start)
;     must pass before "quiet": B exceeds the pair's first-repeat delay
;     AND its repeat interval, so no keyboard byte can land inside a
;     quiet window or after the verdict. The fast pair (BH=0, BL <= 10h)
;     keeps B=6 - exactly the old KQ_MIN speed.
;   - KbSetup: the model check runs FIRST (a PC/XT no longer pays the
;     wait at all), the CURRENT pair is read BEFORE the wait (a real
;     AH=03h AL=06h get is a memory read: no keyboard transmission, so
;     the launch key's chatter cannot touch it) and handed to KbQuiet.
;   - Done (3.70) handed KbQuiet svTyp - the user's pair - but the wait
;     only ran when the speed-up LANDED (svType=1), where the fast pair
;     is the one talking: 3.71 hands KbQuiet 0300h there (B=6, the 3.68
;     window). The svType=0 case never waits (no restore send exists).
;   - KbSet / KbHook / kbOld / kbCnt unchanged. NOT assembled here (no
;     ASMC): assemble -0 and -3 before shipping.
;
; 3.68 KEYBOARD SLOWDOWN AFTER EXIT ("about 1 exit in 5", reported fixed in
; 3.65 but still happening): the typematic probe/set/restore raced the
; break code of the key being released (Enter at launch, ESC at exit).
; Fixed by programming the keyboard only after it has been silent: see
; KbQuiet / KbSet / KbSetup (the full analysis sits above them).
;   - Init's typematic block moved to KbSetup (called from Main after the
;     first paint); Done waits for silence, restores through KbSet and
;     flushes the ring AFTER the wait. New data: kbOld, kbCnt.
;   - NOT assembled here (no ASMC): assemble -0 and -3 before shipping.
;
; 3.67 FULL INDEPENDENT RE-READ ("Revisa el código completo. No sólo las
; últimas revisiones"): every proc, macro and the data map re-examined
; from the entry point, not as a diff of 3.66. One real win:
;   - PERF (End @@epg note walk, both builds): the 3.65 recompute was
;     correct given the *assumed* register budget, but DI is not used
;     inside the loop - only its value (the absolute count low word for
;     the UNKNOWN finalize) must survive it. Push DI, park the invariant
;     stop offset there, restore after @@epd: the 3.64 hoist is safe
;     again. Up to ~48 iterations x ~20 clocks saved per End; the hang
;     class cannot return (the parked register is not the body's scratch).
;   - NO other bugs, dead symbols or unbalanced structures found. The
;     3.66 Init movzx and README stay. All 56 procs and 35 macros live;
;     pads remain the only unreferenced data symbols.
;   - CLEANUP: stamp <4VIEW367>, VMIN=67.
;
; 3.66 FULL RE-REVIEW ("Analiza este proyecto a fondo. Ves función a función:
; 1) Corrige errores 2) simplifica todo lo que puedas 3) Elimina código/
; variables muertas 4) Optimiza para rendimiento en 8086 y 386"):
;   the whole source (procs, macros, data/BSS map and the 3.65 End path)
;   was re-read end to end after the 3.65 regression fix. Verdict:
;   - NO NEW BUGS in the 3.65 landing note walk or any other path. The
;     @@epg stop recompute is the only correct shape (AX is the body's
;     only scratch; parking the stop above the loop is what produced the
;     3.65 hang). Register contracts, push/pop balance, if USE386 nesting,
;     ring discipline (vPos/vTag pair writes, cCnt guards, CACHE_MSK wraps)
;     and the 32-bit compare/DIV sites re-derived clean.
;   - SIMPLIFY (Init geometry, both builds): the linesVis clamp's final
;     "xor ah,ah / mov linesVis,ax" becomes "movzx ax,al" - the same
;     SMART.INC expansion the rest of the geometry block already uses
;     (byte-identical on 8086, native movzx on 386). One remaining hand
;     zero-extend of that form in the whole source.
;   - DOCS: README brought to 3.66 (was stuck at 3.56); buffer size note
;     corrected to the real 12 KiB BUFSZ; recent-fix table extended
;     through 3.65/3.66. No dead procs/macros/variables beyond the
;     deliberate pads (ZPAD/BSSPAD/svSpare/FILEEND/BMEMTOP).
;   - CLEANUP: stamp <4VIEW366>, VMIN=66.
;
; 3.65 REGRESSION FIX ("Revisa el codigo a fondo. Ahora cuando haces End,
; empieza a cargar y cuando esta a punto de llegar al final se cuelga"):
;   - CRITICAL (End's landing note walk, both builds, every End whose walk
;     proved more than linesVis lines - i.e. virtually every End press):
;     the 3.64 "PERF" bullet moved the @@epg note loop's stop offset ABOVE
;     the loop on the argument that its VALUE was loop-invariant. The value
;     was invariant; the REGISTER was not. AX is the loop body's only
;     scratch - the first iteration's "mov ax,word ptr cache[si]" destroyed
;     the parked stop, and from iteration 2 on the loop-top
;     "cmp si,ax" compared the ring index against a cache file-offset
;     word (never equal): the walk spun the 64-entry ring forever, writing
;     vPos/vTag in an endless sweep. The load finished, the landing never
;     came - the reported freeze "a punto de llegar al final". The whole
;     note walk is ~48 iterations of pure memory traffic: the freeze looked
;     exactly like the load still running. FIX: the loop-top recompute is
;     back (the 3.63 shape every path had already proved). A register
;     budget re-derivation shows NO hoist was possible here: AX/BX/CX:DX/SI
;     all walk the loop, DI:BP feed the finalize below, BL is parked on
;     the stack - and the tempting "compare the climbing tag against
;     curLine" is WRONG for the UNKNOWN walk (the curLine VARIABLE still
;     holds the pre-End view at loop time; only CX holds the landing).
;     Cost: ~39 clocks x up to ~48 noted lines per End, noise next to the
;     file walk that precedes it. Lesson recorded for the next sweep: a
;     value is loop-invariant only if some REGISTER survives the body
;     holding it; here none does.
;
; 3.64 FULL RE-REVIEW ("Revisa a fondo todo el codigo completo una vez
; mas. No te centres solo en cambios. Haz todo: 1 corrige errores,
; 2 simplifica todo lo que puedas, 3 elimina codigo/variables muertas,
; 4 optimiza para rendimiento"): the whole 12.7K-line source was re-read
; function by function and variable by variable from scratch (not as a
; diff of 3.63 - every proc, macro and data byte got a fresh look).
; The audit battery (audit_364.py) swept mov reg,0 sites, movzx
; candidates, if/endif nesting, redundant stores after Cpy, rIdx wrap
; shapes, loop-invariant recomputation and the label census; the manual
; pass re-derived every 32-bit compare, DIV-guard, ring wrap and push/pop
; order in the file. NO BUG WAS FOUND in the 3.63 code paths themselves
; (the MAPROW #DE bound, the HEXROWS ceil form, the WrCntRow pad/full
; register contract, RdLine's BP flag vs the EBP dword park, the
; DrwUp1/DrwDn1 dword-count rounding at odd column widths and the End
; note-walk bounds were all re-derived - each is sound); the round's
; work is simplification and dead-work removal:
;   - SIMPLIFY (the POS2CUR macro, 14 sites / 15 if USE386 blocks, both
;     builds): the fix-124
;     macro family had every direction covered EXCEPT the one the code
;     wrote most - fetching a vPos/cache ring entry INTO curPos. The
;     hand-written if USE386 blocks (Main's PgDn re-anchor, ScrUp's hot
;     path + top fetch + ring pop, ScrDn's frontier and top fetches,
;     DrwDn1's bottom and top fetches, DrwCnt's self-heal, DoSearch's top
;     fetch, End's two cache reads, Goto's cache read, GoLine's warm
;     fetch - in both CPU branches) collapse onto ONE macro; IFIDNI picks
;     the AX-scratch order where the 8086 needs the low word stored
;     first, an optional lowfirst replays the two DX sites with the same
;     shape, so EVERY expansion is byte-identical to the block it
;     replaces. End's landing-top store (the fifteenth fold) was a hand
;     copy of VPSTORE's body - now the macro itself.
;   - SIMPLIFY (5 dead stores): Cpy copies the NUL and parks DI ON it
;     (fix 113), so the "mov byte ptr [di],0" after a Cpy rewrote a 0
;     with a 0: StatLoad's dots, DrwSt's sKey tail and ShowInfo's File/Size
;     mode lines dropped it (-4 bytes each, one memory write less per
;     status repaint). FullPath's twin store stays: CpyN copies the
;     length WITHOUT the NUL, there the store is the terminator.
;   - SIMPLIFY (Init's geometry clamps): the below-80 arm and the
;     past-132 arm of the column clamp shared ONE "mov al,80" - the
;     duplicate store and its jmp are one flow now (-4 bytes); the row
;     clamp merged the same way. DrwClr loads its fill value AFTER the
;     MUL instead of pushing it across (-2 bytes).
;   - SIMPLIFY (rIdx wrap): FillStdin and ScrDn wrapped rIdx with
;     "cmp RSLOTS / jae / mov 0" - CachePos's "inc / and mask" idiom is
;     3 bytes less per site and branchless on EVERY line (RSLOTS is a
;     power of two; the ring discipline "line j = slot j mod RSLOTS" is
;     untouched).
;   - SMART.INC (1 site): MousePoll's column load "mov al,scrCols /
;     xor ah,ah" was the one movzx candidate the 3.62/3.63 sweeps missed
;     - movzx now, byte-identical on both builds (the 8086 keeps the
;     same mov/xor pair, the 386 the same-size movzx).
;   - PERF (End's note walk): the @@epg window-note loop recomputed the
;     STOP offset (cHead-linesVis masked and shifted) on every iteration
;     - it is loop-invariant, so the 4-instruction compute moves above
;     the loop: up to ~48 iterations x ~20 clocks saved per End press on
;     an 8086, one instruction stream shorter on the 386.
;   - COMMENTS: RingPaint's header still said "ringN is 23 in file mode
;     and 46 for STDIN" - the 3.17 ring fix made it LINES_VIS (48) /
;     RSLOTS (64); ScrDn/DrwDn1's "mod 46" slot comments corrected too.
;   - AUDITED, NOT CHANGED (the fresh pass's re-derivations): the slide
;     loops' dword count rounds down to 4k bytes - the 2 missed bytes sit
;     on the STATIC border cells of the first/last row for any odd-
;     column mode, and the borders never move; HEXROWS keeps ADD/ADC
;     (INC/ADC would read the AND's cleared CF); the paint pair loops
;     keep LOOP on the 8086 (17 taken) and DEC/JNZ on the 386 (fix 134's
;     measured split); the rail/frame .untilcxz loops stay (46 cycles
;     per frame, the established decision); U2A/U2A32's SI stays in the
;     uses list (the 8086 body needs it; a conditional proc line would
;     trade 4 bytes for churn).
;
; 3.63 FULL RE-REVIEW ("Revisa a fondo todo el codigo otra vez: revisa
; todos los cambios aplicados - corrige errores, simplifica, elimina
; codigo/variables muertas, optimiza"): the 3.61 -> 3.62 diff was re-walked
; line by line first (all 153 changed code lines match the 3.62 claims:
; every push/pop multi keeps the written order, every movzx expansion was
; recomputed for both builds, the MousePoll shr and shl ax,3 sites are
; byte-identical on the 386 and the ~4x-faster 1-bit-shift chains on the
; 8086), then the whole code section (entry point to the data tail) was
; re-read function by function and variable by variable. ONE CRITICAL FIX,
; four missed smart.inc conversions, three simplifications:
;   - CRITICAL (Init, both builds, a 3.20 LATENT BUG): the ring init
;     zeroed vTag ONLY - and tag 0 is a TRUE match for line 0, so the
;     first reader that validates slot 0 against line 0 fetched an
;     UNNOTED vPos[0] = the RAM DOS leaves behind the image. Every such
;     reader fires on the H toggle out of a binary's hex boot (LoadFirst
;     never ran there, so nothing ever wrote vPos[0]): DrwCnt's self-heal
;     anchored the cold fill on the junk - the view parsed from a random
;     file offset (blank or mid-file instead of BOF) - and the fill
;     re-noted the junk start under the valid tag 0, so even Home could
;     not heal it: the whole text session stayed on the junk anchor (the
;     ScrDn/DoSearch/PgDn fetches then validated the re-noted junk
;     self-consistently). vPos sits DIRECTLY below vTag, so the init
;     clears BOTH rings in one BLKFIL (VPOSN*8 bytes): an unnoted slot is
;     now stale for every line EXCEPT 0, and for line 0 the zeroed vPos
;     IS the exact start (BOF). The GoLine warm scans are unaffected
;     (tag 0 never beats their BOF sentinel), and every writer keeps
;     pairing tag = line with vPos = that line's start.
;   - SIMPLIFY (4 movzx sites, both builds): the 3.62 sweep's category-C
;     regex only recognized AX-destination emulations, so four 16-bit
;     BX/CX sites kept hand-written "if USE386 movzx / else xor,mov"
;     pairs that smart.inc v4.02 encapsulates just the same: Init's
;     page-size CX load (scrRows), ShowProg's and DrwBar's column BX
;     loads (scrCols) and DrwCnt's rowCnt BX load. The first, second and
;     fourth reorder the 8086 pair to mov-then-xor (same 5 bytes, same
;     ~13 cycles, flags dead after at every site); DrwCnt's was already
;     mov-then-xor - byte-identical. if USE386 blocks 82 -> 78 (the
;     label-aware count; 3.62's 85 -> 74 rode a label-blind scanner).
;   - SIMPLIFY (DrwCnt + DrwDn1 cold fills, both builds): the per-row
;     tag math computed linesVis-CX as "mov ax,cx / neg ax / add
;     ax,linesVis" - the mov/sub form is one instruction and 2 bytes
;     less per row (23 rows per fill), the same value and the same
;     flags (dead at both sites: the add of curLine re-sets them).
;   - SIMPLIFY (Main's Goto text path, both builds): the "typed 0"
;     test kept the two-test form (test ax,ax / jnz / test dx,dx / jnz)
;     while its hex twin has ridden the one-form (mov cx,ax / or cx,dx /
;     jnz) since 3.42. CX is dead there (AtoU32 restored it, @@gw
;     reloads it): -2 bytes, one instruction less, one idiom for both.
;   - SIMPLIFY (BLKFIL + MAPROW's 8086 branch): the last three
;     single-operand push/pop pairs (the cell doubler's push ax / push
;     ax, the three-word product's m_lo/m_hi push and pop) ride the
;     multi form - byte-identical, the 3.62 rule completes.
;   - AUDIT: if USE386/endif nesting re-walked (74 -> 70 blocks), all
;     HLL closers (incl. the .untilz/.untilcxz/.untilnz variants and
;     label-prefixed openers) re-paired, bracket balance exact, 56/56
;     procs and 34/34 local macros referenced, no dead variables (the
;     unreferenced ZPAD/BSSPAD/svSpare/FILEEND/BMEMTOP are the pads and
;     the cut stamp, all documented), no placeholders, no straight-line
;     dead stores, per-proc local-label duplicate scan clean. The smart.inc
;     "NOT TOUCHED" list of 3.62 re-verified (32-bit movzx, the CL=33
;     CPU probe, FullPath's CL=2 subfunction, the setfield/getfield
;     judgment).
;   - CLEANUP: stamp <4VIEW363>, VMIN=63.
;
; 3.62 SMART.INC LEVERAGE PASS ("No necesitas esto. Ten en cuenta que
; smartinc ya lo encapsula. Revisa mas cambios que se puedan hacer para
; sacar partido a smart.inc"): every hand-written "if USE386 / else /
; endif" pair whose expansion smart.inc v4.02 already encapsulates is
; now one macro line, and the adjacent single push/pop pairs ride the
; multi-operand form. The macro semantics were verified against the
; shipped v4.02 source line by line: shl/shr with an imm8 count expands
; to REPEAT val 1-bit shifts on the 8086 and passes through natively on
; the 386 (no macro is even defined there); movzx on the 8086 emits
; "mov al,val / xor ah,ah" (MOV first, XOR after - also correct with the
; high half as source) and passes through on the 386; push/pop with
; several operands is a FOR loop emitting the operands in written
; order - always byte-identical to the singles. Changes:
;   - SIMPLIFY+SPEED (MousePoll, 8086 build): the click mapping's /8
;     row/column math kept the fix-216 anti-pattern "mov cl,3 /
;     shr cx,cl" twice (~4+8+4N = 24 cycles per shift on an 8086 vs 6
;     for three 1-bit shifts). Bare "shr cx,3 / shr dx,3" rides the
;     macro: the 8086 build is ~4x faster per click (+4 code bytes),
;     the 386 build is byte-identical. The (scrCols-2)*8 block (the
;     3.58 "if USE386 shl ax,3 / else shl ax,1 x3 / endif" merge the
;     user flagged) collapses to one "shl ax,3" - byte-identical on
;     BOTH builds (the macro emits exactly the two old branches).
;   - SIMPLIFY+SPEED (MousePoll's drag wait, 8086 build): the "/8 ->
;     row" shift takes the same treatment - "shr dx,3" replaces the
;     mov cl,3/shr dx,cl pair (+2 bytes, ~4x faster per drag poll);
;     the 386 build is byte-identical.
;   - SIMPLIFY (8 movzx sites, both builds): Init's width load,
;     DrwDn1's vSlot load, PopUp and PopAsk (two each), Done's restore
;     scrRows load and U2A's AH2AX kept hand-written "if USE386 movzx /
;     else mov,xor" pairs that smart.inc already encapsulates. Bare
;     movzx now: byte-identical at the five mov-then-xor sites, and at
;     the two xor-then-mov sites (Init's scrCols, Done's scrRows) the
;     8086 pair reorders to mov-then-xor - the same 5 bytes and the
;     same ~13 cycles (10+3 vs 3+10). AH2AX (down to one call site,
;     inside U2A's 8086 branch) is deleted - macro count 35 -> 34; the
;     call site uses movzx directly.
;   - SIMPLIFY (20 push/pop collapses, both builds): MAPROW's travel
;     EAX rebuild, SeekSoft's base pops, RingPaint's WrCntRow loop
;     save, Main's hex-Goto target parking (push and pop), ScrDn's
;     CX/AX/DX bracket around GoLine, GoLine's scan-input pair,
;     WalkMax's limit pair, CFEND's BX/DX save (the per-line-end macro
;     - byte-identical, so the hot path does not move), FillBuf's AX/DX
;     bracket around the high-water test and its @@rdn pops, RdLine's
;     and HexRow's ES=DS idioms, the DrwBar @@bar and DrwSt @@pcalx
;     EBX rebuilds, AtoU32's digit/cursor parking and U2A32's EAX
;     rebuild ride "push a,b" / "pop a,b" - one source line per pair
;     less, byte-identical everywhere (the macro is a FOR loop in
;     written order; the order-sensitive 3.61/3.09 comments stay).
;   - NOT TOUCHED (deliberate): BLKCP/BLKFIL's "movzx ecx,cx" and every
;     32-bit movzx ("movzx eax/edx/ecx") - smart.inc's emulation only
;     covers AX/BX/CX/DX 16-bit destinations, so on the 8086 build the
;     macro would raise "destination not supported"; they stay under
;     if USE386. Init's CPU probe keeps its "mov cl,33 / shr ax,cl" -
;     the CL form IS the probe (a 286+ masks CL to 5 bits, an 8086
;     shifts the full count; a bare "shr ax,33" would emit the 186+
;     imm8 form and break the V86 detection). FullPath's "mov cl,2" is
;     the AX=7160h subfunction, not a shift. FastIMul/FastMul/JFAST/
;     setfield choices re-verified current (setfield/getfield still
;     have no packed bit fields to serve; the bare "mov al,X /
;     xor ah,ah" pairs outside if USE386 are already optimal on both
;     builds - the macro emits the same bytes on the 8086 and movzx is
;     the same 5 bytes as the pair on the 386).
;   - AUDIT: the if USE386/endif nesting re-walked (85 -> 74 blocks),
;     .if/.endif, .while/.repeat/.for/.switch closers re-checked,
;     bracket balance exact, 56/56 procs and 34/34 macros referenced;
;     every changed line's expansion computed for both builds against
;     smart.inc v4.02's macro bodies (the include is unchanged, still
;     v4.02).
;   - CLEANUP: stamp <4VIEW362>, VMIN=62.
;
; 3.61 PERF ROUND ("Analiza a fondo y mejora el rendimiento real y el
; rendimiento percibido"): the walk engine re-read end to end with the
; measured cost model of every prior fix (RdLine's ~10.6 cycles/byte on
; the 386 SWAR scanner, ~24 on the 8086 pairs; the seek/refill DOS
; prices; the note structure of the ring caches) hunting the paths that
; still pay whole-file work for a bounded jump. ONE CRITICAL FIX, ONE
; headline optimization, one paint-loop win rode along:
;   - CRITICAL (GoLine, 386 build, a 3.37 LATENT BUG): the 386 entry
;     loaded the walk limit as "push cx / push si / pop esi" = SI:CX -
;     the CALLER'S PAIR SWAPPED. GoLine's ten callers all pass CX LOW,
;     SI HIGH (GET32 var,cx,si loads var+0 into CX; fix 250: "SI rides
;     as the high word"; ScrDn's @@sdng builds cx=ax/dx=si explicitly),
;     so every 386-build GoLine since 3.37 walked (low<<16|high) lines:
;     for any target below 65536 that is target*65536 iterations, the
;     walk always broke at EOF and LANDED THERE. The scrollbar click/
;     drag, GotoBm, the PgDn/Up/DoSearch stale-tag re-anchors and End's
;     shallow ring all jumped to EOF on the -3 build; the 8086 build was
;     always right (its .while consumes CX:SI low-first, matching the
;     callers). ROOT CAUSE: 3.37's counter fusion was copied from
;     WalkMax, whose OWN convention is CX high / SI low - the Goto
;     handler documents "(CX high, SI low)" at its WalkMax call site and
;     pushes in that order, and WalkMax's 386 entry is CORRECT for its
;     convention. The 3.37 emulator battery missed it: its Goto runs
;     through WalkMax (no swap there), its small files left eofSeen set
;     (no @@sdng) with no slot aliasing (no @@upgo) and it has no mouse
;     (no drag) - every GoLine caller path stayed dead on -3. Found in
;     3.61 while wiring the warm start's scan input through the same
;     pair, then confirmed with a byte-level Unicorn run (CX=150/SI=0
;     through push cx/push si/pop esi -> ESI=0x960000, not 0x96). FIX:
;     push SI (high) down FIRST, push CX second (the 3.09 DrwBar idiom)
;     - EDX/ESI see the true target; WalkMax is untouched.
;   - PERF+PERCEIVED (GoLine, both builds): the proc walked from BOF on
;     EVERY call - the scrollbar drag's GoLine per row change, the PgDn/
;     PgUp/DoSearch fallback re-anchors and the second Goto near the
;     first all re-parsed the whole file for a jump the ring already
;     knew. The vPos ring holds up to 64 EXACT line starts - every
;     writer pairs tag = the ABSOLUTE line with vPos = that line's
;     start (LoadFirst, the cold paints, DrwUp1/DrwDn1, ScrUp's window
;     notes, GoLine/WalkMax/CountFull/DoSearch), the SAME trust ScrUp/
;     PgDn/DoSearch already put in ONE validated slot. GoLine now scans
;     the 64 tags (386: one dword compare per slot, EAX/EDX; 8086: the
;     AX/DX pair, BX walks), keeps the LARGEST tag <= the target and
;     walks ONLY the delta from there. Line starts are strictly
;     monotonic in the line number (every line consumes its own EOL),
;     so anchor <= target walks forward only; the walk counters start
;     at the anchor (EDI/DI:BP = the absolute line - the notes stay
;     exact, the DI:BP break-line contract of ScrDn's @@sdng rides) and
;     ESI/CX:SI carry the delta. When the target's own start is already
;     noted (delta = 0) the proc parks with ZERO consumption - the 386
;     takes the jz @@gld, the 8086 passes the .while zero times. No
;     anchor <= the target (all tags above it): the BOF start is
;     byte-identical to the old behavior - the scan can only help,
;     never hurt. Measured classes: the drag's row change on a big file
;     drops from O(file) to O(row delta) - a top-to-bottom drag that
;     re-walked ~22 x half the file now scans the file once in total;
;     a click/goto within 64 lines of the last walk costs <= 64 lines
;     instead of the whole file (~150x on the 9845-line source); the
;     PgDn @@pdwlk and DoSearch @@srwlk fallbacks (a stale top tag)
;     shrink the same way. The scan itself is 64 compares (~2K cycles
;     on an 8086, ~700 on a 386) against walks of thousands of RdLine
;     calls. Correctness audited per writer: a tag is written ONLY as
;     an exact (line, start) pair by an actual parse, so a hit is an
;     exact anchor by construction; SeekSoft anchors the reader at the
;     anchor's start (in-block = no DOS, else the usual hard seek); the
;     walk count = target - anchor is computed in LINES BEFORE the call
;     and parks on the stack across it (SeekSoft's movzx edx + the DOS
;     call kill DX; curPos is a byte offset and never part of the
;     count); cCnt = 0 before the walk keeps the
;     ring contract (the last cCnt entries are the walked lines, all
;     readers guard with cCnt); the 8086's CX/SI survive SeekSoft (CX
;     is the documented contract, SI its body never touches).
;   - PERF (WrCntRow, 386 build): both pair loops stored cell 2 by
;     reloading AL from BL and re-storing AX; BX already holds the
;     cell (BL = the c2 char parked by mov bl,ah, BH = ATTR_CONT), so
;     "mov es:[di+2],bx" replaces the reload + its own advance in @@pp
;     (2 instructions per pair less) and the bare reload in @@p (1 per
;     pair). The 3.32 contract rides unchanged: the LEA stays flagless
;     and the jnc @@feven keeps shr cx,1's own parity (DEC/JNZ don't
;     touch CF). ~3 cycles per pair - ~2.6K per 23-row full repaint,
;     and -8 code bytes total.
;   - AUDIT NOTES, not changed: the boot path re-verified once more
;     (ParseCmd, Init's zero/clears/typematic probe, the LFN open,
;     DetectBinary's in-place probe, hexMode-before-capture, LoadFirst's
;     capture and the zero-I/O first frame) - the 3.59 perceived-latency
;     work holds; ShowProg/FillBuf's per-refill gauge and the HLT idle
;     paths re-read; U2A32/FastMul/NRM32's cold-path forms stay (the
;     previous rounds measured them); the drag wait, the pop-up waits
;     and Main's poll keep their labeled HLT wake paths.
;   - CLEANUP: stamp <4VIEW361>, VMIN=61.
;
; 3.60 THIRD FULL PASS ("Analiza a fondo este proyecto. Detecta y corrige
; errores. Simplifica lo que puedas. Elimina codigo y variables muertas.
; Optimiza para rendimiento en 8086 y 386"): a fresh end-to-end read of
; every proc (56/56), every macro (35/35) and the whole data/BSS map,
; with an extended mechanical battery on top of 3.57's (mov reg,0 scan,
; add/sub reg,1 audit, push/pop balance per proc, HLL AND conditional-
; assembly nesting walks that understand label-prefixed "@@wl: if USE386"
; and the .untilz/.untilnz/.untilcxz/.endf/.switch closers, a dead-store
; scan over straight-line windows and a duplicate-.case check over Main's
; 30-case dispatcher). Verdict: zero errors, zero dead symbols beyond the
; deliberate pads (ZPAD/BSSPAD/svSpare), the stamp and BMEMTOP; the whole
; add/sub reg,1 family (23 sites) is load-bearing - every one feeds an
; adc/sbb pair; every duplicated cmp rides the SWAR scanners or is a
; USE386 branch twin; every unbalanced push/pop is a shared tail, a
; multiple-exit epilogue or a macro-owned save. Changes:
;   - PERF (DetectBinary, 386 build): the 512-byte classify loop kept
;     "loop @@cl" with no USE386 split - the last unsplit LOOP on a
;     386-reachable path (HexRow's @@bl/@@al took the split in 3.44's
;     round, the RdLine/CountFull scans in fix 134). LOOP costs 13
;     cycles taken on a 386 against DEC/JNZ's 9: the boot probe now
;     runs the DEC/JNZ form and the 8086 keeps LOOP (17 taken beats
;     DEC/JNZ's 19 there - the two idioms swap sides exactly like
;     fix 134 documented). Flags are dead past the exit either way:
;     FastIMul/cmp rebuild them, and inside the loop the LODSB head
;     reloads everything the DEC touches. Same bytes scanned, same
;     verdict, <=2K cycles less on the 386 boot.
;   - AUDIT NOTES, not changed: the boot path re-verified once more
;     (ParseCmd's 64-char cap and quote handling, Init's geometry
;     clamps and ringN*vCache sizing, DetectBinary's in-place probe,
;     the skip-LoadFirst binary boot, LoadFirst's capture and the
;     first frame's zero-I/O RingPaint/DrwBar pin); the vCache clear
;     covers exactly the slots both modes read (48 file / 64 STDIN,
;     the file-mode readers wrap at ringN or LINES_VIS, never past);
;     .startup + the CS/DS/ES trio stays EXE-safe by design; HexB's
;     four 1-bit shifts beat shr al,cl by 8:24 on an 8086; U2A's
;     division chain and ShowHelp's AH=02h loop are cold-path forms
;     the previous rounds already measured and kept.
;   - CLEANUP: stamp <4VIEW360>, VMIN=60.
;
; 3.59 LOAD ROUND ("Cenrate en la carga del archivo, la visualizacion y
; el rendimiento percibido. Acelera la carga del programa, que tarde
; menos desde que se abre hasta que dibuja"): the whole boot path re-read
; end to end (ParseCmd -> Init -> open -> FullPath -> DetectBinary ->
; LoadFirst -> first Draw; FillBuf/GetByte/RdLine audited again as the
; read engine behind it). Changes:
;   - LOAD, THE HEADLINE (binary files, both builds): the boot set
;     hexMode AFTER LoadFirst, so every binary file paid the full text
;     capture of linesVis "lines" the hex view never reads (HexDraw
;     seeks per row; DrwBar/DrwSt in hex use HEXROWS/fileSize, never
;     totLines). Worst case a blob without a 0Ah..0Dh byte drove the
;     consume-only scanner through the WHOLE file at ~24 cycles/byte
;     (8086) before the first frame - seconds of dead work. Now hexMode
;     is set BEFORE the capture and the boot skips LoadFirst for
;     binFile (one .if/.else, no added state). The H toggle (case 23h)
;     already resets vcValid/curLine/curPos/cCnt, so the toggled text
;     view re-derives itself from scratch; the only visible edge is the
;     scrollbar thumb of a <linesVis-text-line binary toggled to text:
;     it pins one cell (nothing proven yet) instead of painting a full
;     bar off binary-junk lines, and heals on the first EOF scroll.
;   - LOAD (DetectBinary, both builds): the 512-byte probe read one
;     byte per GetByte call (~40 cycles/byte on an 8086 - the call+ret
;     plus the bIdx/bLen tests each, the figure HexRow's fix-227 note
;     measured) into hxBuf and classified the COPY. The proc is the
;     file's FIRST reader (boot contract: bLen/bIdx/hFull are 0), so it
;     now primes the block with ONE FillBuf and classifies min(512,
;     bLen) bytes IN PLACE with the same LODSB window: no copy, no 512
;     call/ret pairs, no ES=DS fix-up, no USES frame (Init holds no
;     registers across the call). The reader state left behind is
;     byte-identical (bIdx never moved - LoadFirst's SeekSoft stays
;     the no-op in-block rewind; a short file no longer re-seeks at
;     all). Empty file keeps the old verdict path (jcxz @@rst: 0*20 >=
;     0 would otherwise flip an empty file to hex).
;   - FIXED (Init geometry, both builds): the columns sanity clamp was
;     a SIGNED .if (fix 93's class) - a 128..132-column VESA text mode
;     read as a negative byte, took the "< 80" arm and shrank the
;     documented 132-col support to 80 columns. The clamp is a raw
;     unsigned compare now; the rows clamp rides the same idiom - its
;     signed .if was provably equivalent for every byte value (61..127
;     is a positive byte past 60, 128..255 reads negative below 25;
;     the 3.59 simulation found zero behavioral difference), so that
;     one is uniformity, not a fix, and the linesVis clamp stays safe
;     (scrRows <= 60 keeps its operand positive).
;   - VISUALIZATION (first frame, both builds): re-verified that the
;     first Draw costs ZERO file I/O on every path - text boots paint
;     from the captured slots through RingPaint, hex boots seek+copy
;     per row from the block DetectBinary primed, and the boot's one
;     ShowProg still rides that same single FillBuf. Chrome-first
;     (fix 30) and the two StatLoad markers stay: they ARE the
;     perceived-latency feature the user watches while DOS opens the
;     file. wDest audited for the skipped capture: it is statically
;     initialized (dw offset lBuf, outside the zeroed block) and every
;     RdLine caller sets it anyway.
;   - DOCS: five stale "32 KiB" claims corrected to 3.23's BUFSZ of
;     12 KiB (RdLine's engine note with its 12-reads-per-385-KB figure,
;     GetByte's engine note and its fix-129 rationale which still
;     argued from BUFSZ=8000h, SeekSoft's block note, ShowProg's
;     repaint-per-block count) and BUFSZ's own equ comment reworded
;     ("was 16 KiB since 3.17" - as written it read like 3.23 kept
;     16 KiB). Historical fix-log entries keep their period figures.
;   - AUDIT NOTES, not changed: BLKFIL's byte-count contract re-checked
;     at all three sites (Init's ringN*256 / VPOSN*4 and DrwClr's
;     linesVis*rowLen are BYTE counts the macro converts - the fills
;     are exact); DetectBinary has one call site and LoadFirst one,
;     neither with caller registers live; ParseCmd's 64-char cap
;     writes the NUL inside fName's 65 bytes; the mechanical battery
;     re-run clean (zero dead symbols beyond the image anchors, no
;     jump-to-next-line, no self copies).
;   - CLEANUP: stamp <4VIEW359>, VMIN=59.
;
; 3.58 SECOND FULL PASS ("Da otra batida completa. Ves funcion a funcion
; y variable a variable"): every proc, macro and state variable re-read
; and re-verified (56/56 procs referenced, zero dead; .if/.endif 156/156,
; .while 9/9, .repeat 10/10, .for 2/2, .switch 1/1; bracket balance
; exact; the three pure-hex-bracket operand sites of the image re-checked
; byte-exact: the 0040:0049 mode byte, the 0040:0084 rows-1 byte and the
; 0:0471h Break latch). Changes:
;   - DEAD GUARD (DoSearch, both builds): the forward-scan vPos anchor
;     was wrapped in ".if (!hexMode)" - unreachable since the 3.42 entry
;     gate (!isFile || !srValid || hexMode) started answering AL=0
;     before any scan runs. hexMode is provably 0 at the block, so every
;     forward search paid a cmp+jne pair for nothing: wrapper deleted,
;     labels and body unchanged.
;   - PERF (MousePoll, 386 build): the (scrCols-2)*8 column math ran
;     "shl ax,2" plus the shared "shl ax,1" (3.25's P4 merge left the
;     third shift outside the branch). The 386 takes ONE "shl ax,3"; the
;     8086 keeps its three 1-bit shifts, now inside the branch: -2 code
;     bytes and one instruction less per click.
;   - SIZE (Main, both builds): Ctrl+Right loaded hWinMax into DX and BX
;     and subtracted 10 from DX; "mov bx,hWinMax" + "lea dx,[bx-10]" is
;     3 bytes less and flagless (the .if re-compares) - the same idiom
;     the 3.29 PopAsk/DrwCnt LEAs use. The 3.14 AL-flag contract rides.
;   - DOCS: six stale comments corrected - Init's fix-119 note still
;     said "clears 23 slots, not 46" (the clear is ringN*256 bytes: 48
;     file-mode slots, 64 STDIN slots, since 3.17); DrwCnt's and
;     DrwUp1's vPos index notes still said "and 31 / line mod 32"
;     (VPOSN is 64 since 3.20); WrCntRow's and RdLine's dispatch and
;     capacity notes still named the LINEWID equate that 3.23 deleted
;     (the wrap cap is the visCols variable now).
;   - AUDIT NOTES, not changed: F3/F9's no-pattern path returns the
;     BIOS AL=0 of the function key itself, so no fix-232 xor guard is
;     needed there; CountFull's 386 hasless SWAR re-verified against
;     500k random dwords (0 mismatches); GoLine/WalkMax's EDI/ESI
;     counter fusion, CountFull's cfValid resume math, the PgDn
;     re-anchor chain (paint below-line note -> slot validation) and
;     the End KNOWN/UNKNOWN landing logic re-verified, no change.
;   - CLEANUP: stamp <4VIEW358>, VMIN=58.
;
; 3.57 FULL AUDIT + FIX ROUND ("Analiza a fondo este proyecto. Detecta y
; corrige errores. Simplifica lo que puedas. Elimina codigo y variables
; muertas. Optimiza para rendimiento en 8086 y 386"):
;   - AUDIT: full re-read of every proc and macro plus a mechanical
;     battery over the source (per-symbol reference counts, a
;     jump-to-next-line scan, an adjacent-duplicate scan and an
;     @@-label reference walk per proc). Result: zero dead procs,
;     macros or equates beyond the deliberate pads (ZPAD/BSSPAD/
;     svSpare), the stamp and BMEMTOP; the state block is fully live
;     (3.56's claim re-verified); ONE unreferenced label found (Main's
;     @@coal, a fall-through marker with no jump targets) - removed.
;     Register contracts re-verified at the edited sites.
;   - CRITICAL (End KNOWN, ESC abort - the 3.30 fix severed by the 3.48
;     gate, both builds): after an ESC-aborted KNOWN tail walk the
;     landing logic zeroed AX:DX (the 3.30 rule: "routes to GoLine"),
;     but the 3.48 round changed the gate to .if (cx || dx) with CX:DX
;     = curLine for the KNOWN branch. The zeroed pair was dead: an
;     abort with cCnt > linesVis (the ESC arrives after the walk's
;     second 16-line poll - the first poll finds nothing queued)
;     re-entered the deep branch and read cache[cHead-linesVis] =
;     start(frontier-linesVis), a start BELOW the abort frontier, and
;     tagged it under the VALID absolute tag curLine. The paint then
;     showed a page ~linesVis above the frontier while the status
;     named the last page, and the next Up fetched the poison (the
;     exact 3.30 "End y despues el visor salta a lineas del final"
;     class, reachable by mashing ESC during a slow End on a known-
;     size file). FIX: the escHit zeroing clears CX:DX now, so the
;     gate fails and the shallow branch routes KNOWN to
;     GoLine(curLine), which heals the tags exactly. The non-abort
;     paths are byte-identical (escHit=0 never touches CX:DX; AX:DX is
;     dead after the gate).
;   - SAFETY (DrwUp1/DrwDn1, both builds): the vcTop gate passed jeL
;     to CMP32J, whose jeL variant lets a HALF-EQUAL pair (high words
;     equal, low words differ) FALL THROUGH - into @@hot here, while
;     CMP32J's own contract says a half-equal pair must take the jneL
;     (cold) path (the Home/hex-End/hex-Goto sites lay @@hm/@@hmo/
;     @@gdhs right after the macro, so their fall-through IS the jneL
;     body; the two painters did not). DrwUp1's hot path parses the
;     top line into "dec vSlot" - a slot exact only when vcTop is
;     EXACTLY curLine+1 - so a half-equal pair must go cold; DrwDn1's
;     hot fetch is tag-validated but the cold fill is the honest
;     answer when the cache does not hold exactly this view. Both
;     sites take the no-jeL form now (equal falls to @@hot, ANY
;     difference jumps @@cold): same 4 bytes, no reachability change
;     (a half-equal pair requires vcValid=1 with vcTop != curLine+-
;     1, which every vcValid writer makes impossible - hardening).
;   - SIMPLIFY (ScrUp, both builds): @@giveup and @@scanout were two
;     back-to-back copies of the same 4-instruction tail (RESTPOS
;     tmpPos / call SeekSoft / xor al,al / ret). @@giveup now shares
;     @@scanout's tail: -18 code bytes per build (4x3-byte A1/A3
;     pair stores + call + xor + ret), identical behavior.
;   - PERF (ScrUp @@wdog, both builds): "mov ax,di / and ax,1FFFh /
;     jnz" is "test di,1FFFh / jnz" - the mask rode a dead AX round
;     trip; -1 byte and -2 clocks per 8192-line check, and the form
;     matches WalkMax/DoSearch's poll idiom (test di,0Fh). Flags and
;     semantics identical (DI is the 16-bit scan counter on both
;     builds).
;   - PERF (DrwDn1 @@fl, both builds): the cold fill recomputed
;     "mov dx,word ptr curLine+2" every row for the tag's high word.
;     curLine is invariant across the loop (RdLine preserves DX via
;     its uses list and touches no curLine), so the load rides ONCE
;     before @@fl and the loop keeps only "adc dx,0": -14 clocks/row
;     on an 8086 (one memory fetch + EA) and -4 prefetch bytes/row on
;     a 386, 0 net code bytes, ~-320 clocks per cold repaint.
;     DrwCnt's twin loop CANNOT take the same hoist - its DX is the
;     live vPos cursor parked across RdLine (3.20's contract).
;   - CHECKED, NOT CHANGED: (a) BLKCP and the 386 dword slides need a
;     4-aligned byte count - a count == 2 mod 4 (scrRows odd x an odd
;     column count, or linesVis even x an odd column count) drops the
;     tail word; reachable only on vendor-odd VESA text modes (81..131
;     columns), cosmetic, and fix 154 documents the same constraint
;     for BLKCP's call sites; (b) CountFull's @@dpcr/@@ppcr "dec dx /
;     jnz" after a block-edge CR is provably never taken (a block-edge
;     CR is always its window's last byte) - harmless; (c) End's
;     @@epg note walk recomputes the loop-invariant stop offset per
;     iteration - every register is live there (CX:DX tags, BX/SI
;     cursors, DI:BP needed by @@ucl), a hoist would cost the push/pop
;     it saves; (d) the SeekSoft AH=42h CF and the 3.48-3.56 dword
;     forms re-verified, no change.
;   - CLEANUP: stamp <4VIEW357>, VMIN=57.
;
;
; 3.56 FULL PROJECT REVIEW:
;   - AUDIT: no dead procs/macros; retired names (progSize, idleCnt,
;     tailEnd, walkMode, liveLast, estDone, srSave2, wrapTop, barCells)
;     exist only in history comments. State block fully live.
;   - PERF 386: Goto landing cache->curPos dword; DrwDn1 hot bottom
;     vPos->curPos dword. Completes the 3.53-3.54 dword sweep on the
;     remaining scroll/land paths.
;   - KEYBOARD 3.55 kept: KeyAvail/EatEsc DS=40h, Done mouse show,
;     full exit restore (ring, typematic, ^C, Break, screen, cursor).
;   - README.md added with features, keys, build, restore notes.
;   - CLEANUP: stamp <4VIEW356>, VMIN=56.
;
;
; 3.55 KEYBOARD PATH AUDIT (KeyAvail/EatEsc/ReadKey/coalesce/Done):
;   - AUDIT: BIOS ring addressing (KeyAvail/EatEsc/ReadKey/End flush),
;     typematic proof (Init 3.40 read-back) + Done restore of the proven
;     pair only, ^C flag save/restore (INT 21h AH=33h), Break latch clear
;     (0040:71 bit 7), ring flush at exit, HLT+INT 28h idle (Main +
;     ReadKey) with labeled wake paths (SMARTPP P13), key-repeat coalesce
;     (same-scan drain, one paint per burst), ESC abort EatEsc in walks.
;     No logic defects. Exit paths all reach Done (Main ret, open error).
;   - OPT (KeyAvail, EatEsc): switch from DS=0 / [bx+400h] to DS=0040h /
;     [bx] - same physical cells, shorter encoding, one model with ReadKey.
;     Hot path is the Main idle poll and the coalesce drain.
;   - RESTORE (Done): after ring flush + typematic + ^C + Break latch +
;     file close, SHOW the mouse (INT 33h AX=1) when mPres - Init showed
;     it, paints hide/show around VRAM, exit must not leave the software
;     cursor suppressed for the parent shell.
;   - KEPT: typematic 30cps only after positive proof, HLT IF=1 invariant,
;     coalesce same-scan only (other keys paint immediately), End ring
;     flush (tail=head) so typematic End does not re-enter CountFull.
;   - CLEANUP: stamp <4VIEW356>, VMIN=55.
;
;
; 3.54 DWORD SWEEP + FULL AUDIT ROUND:
;   - AUDIT: SeekSoft (in-block/empty/hard+GET32), ScrUp/ScrDn note chains,
;     End landing + PgUp window notes, GoLine/WalkMax/CountFull contracts,
;     RdLine @@dones/unget 32-bit adjust, DrwCnt self-heal, DrwUp1/DrwDn1
;     slides, HexRow block copy, CachePos, FillBuf/GetByte, Main PgUp/PgDn
;     re-anchor. No new logic defects; 3.50-3.53 fixes remain correct.
;   - PERF 386: more vPos/cache -> curPos dword fetches on the hot paths:
;       * Main PgDn re-anchor (every text PgDn)
;       * ScrDn multi-consume top validate
;       * ScrUp @@moved ring pop
;       * DrwDn1 cold fill top
;       * DrwCnt self-heal (every cold repaint)
;     Each saves ~8 cycles vs the AX/DX pair on a 386. 8086 pair form
;     unchanged (byte-identical in those blocks on -0).
;   - 8086: no further safe wins on the already-tight hot paths (KeyAvail
;     direct ring, RdLine SWAR/pair scanners, SeekSoft in-block arithmetic,
;     ADD2/SUB2, VPSTORE). SeekSoft AH=42h CF left unchecked (historical:
;     DOS accepts seeks to any offset within the volume; an error path
;     would add code for a case that does not arise on valid handles).
;   - CLEANUP: stamp <4VIEW356>, VMIN=54.
;
;
; 3.53 CLEANUP + 386 DWORD MICRO-OPTS ROUND (full source pass: errors,
; dead state, simplify, 8086/386 performance):
;   - AUDIT: every proc/macro still referenced (zero dead symbols beyond
;     the intentional pads ZPAD/BSSPAD/svSpare/FILEEND/BMEMTOP). State
;     block re-classified: scMark, scanning, stEvery, rowCnt, lfnAvail,
;     cfValid/cfCR/cfPos/cfLines, wNote, escHit, barNum/barDen, rdHi all
;     live. No further logic defects found beyond the 3.50-3.52 series.
;   - SIMPLIFY (ScrUp hot path): the 3.50 inner ".if (cCnt)" around
;     dec cCnt was redundant - the outer ".if (cCnt)" already gates the
;     whole fetch. Bare dec (1 instruction less on every successful Up).
;     The @@moved guard stays (scan-depth edge).
;   - PERF 386 (five dword sites on the scroll/search hot paths):
;       * ScrUp hot vPos -> curPos
;       * ScrUp upslow vPos -> curPos
;       * ScrUp @@moved note walk cache -> vPos
;       * ScrDn frontier vPos -> curPos
;       * DoSearch top re-anchor vPos -> curPos
;       * End landing cache -> curPos and curPos -> vPos
;     Each replaces a 4-memory-op pair with one dword load + one dword
;     store (~8 cycles less per hit on a 386). The 8086 paths stay
;     byte-identical pair form. Hot Up/Dn/PgUp profiles benefit on -3;
;     -0 image unchanged in those blocks.
;   - KEPT: 3.52 End vPos low/high order, 3.51 SeekSoft GET32, 3.50
;     @@moved cCnt guard and @@upgo vcValid clear, 3.49 rescan watchdog.
;   - CLEANUP: stamp <4VIEW356>, VMIN=53.
;
;
; 3.52 END LAST-PAGE FIX ("Al hacer END no muestra el final del archivo.
; Se queda antes, es como si faltase la ultima pagina. En Hex tambien"):
;   - CRITICAL (End KNOWN/UNKNOWN cache landing note, both builds): after
;     reading cache[cHead-linesVis] into curPos the low then high words
;     left AX = HIGH(curPos). The following "mov word ptr vPos[bx],ax"
;     stored that HIGH into the LOW half of the landing slot (and the
;     next store wrote high into high) - vPos[top] = (hi,hi) instead of
;     (lo,hi). DrwCnt's self-heal sees a matching vTag and rewinds
;     curPos to that bogus start: for any file < 64KB hi=0 so the paint
;     snapped to BOF while the status bar showed the last page ("falta
;     la ultima pagina"). Larger files sought to a nonsense offset.
;     FIX: reload LOW from curPos before the vPos store (same shape as
;     VPSTORE). The ring-derived curPos itself was already correct; only
;     the note was poisoned, so the first paint after End was wrong and
;     every later Up/Dn that validated the slot stayed wrong.
;   - Hex End is pure arithmetic (HEXROWS-linesVis) and does not use
;     vPos; a wrong text End left curLine/totLines consistent with the
;     last page, so toggling to hex (which resets to BOF) then pressing
;     End again was the path that "also failed" when the user compared
;     status vs content after a text End. Hex path re-checked: no defect.
;   - KEPT: 3.51 SeekSoft GET32, 3.50 cCnt guards, 3.49 rescan watchdog.
;
;
; 3.51 SEEKSOFT HARD-SEEK FIX + FULL AUDIT ROUND:
;   - CRITICAL (SeekSoft @@hard, both builds): the 3.48 SEEKBACK anchor
;     did "mov ax,word ptr curPos / sub ax,SEEKBACK / sbb dx,0" with DX
;     still holding residual state from the in-block test (high of the
;     curPos-bBase difference on the 8086 jc/jnz paths, bLen or stale
;     on the 386 path). Backward seeks past a dead block then programmed
;     a wrong 32-bit base (often near 4 GB on the borrow path). Deep
;     files desynced bBase/bIdx; ScrUp's rescan and End->Up sought to
;     the wrong place and navigation at the end hung or jumped. FIX:
;     GET32 curPos,ax,dx before the subtract so both words are live.
;   - KEPT: the 3.50 cCnt underflow guards and the @@upgo vcValid clear.
;   - AUDIT: SeekSoft in-block / @@empty / @@hard, CachePos, FillBuf,
;     GetByte, ScrUp/ScrDn note chains, End window notes, GoLine from
;     BOF contract, DrwUp1/DrwDn1 slides, HexRow block copy. No further
;     defects found in the hot paths. bIdx after @@hard stays a low-word
;     sub (SEEKBACK <= 4096 always fits; two's complement is exact
;     across a single 64K boundary).
;   - CLEANUP: version stamp <4VIEW356>, VMIN=51, title strings ride it.
;
;
; 3.50 NAVIGATION HARDENING + CLEANUP ROUND ("revisa a fondo y corrige
; errores. Examina la navegacion con subiendo y bajando al final se
; cuelga. Limpia el codigo y optimizalo para rendimiento"):
;   - REVIEW: full re-read of ScrUp (hit/upslow/upgo/rescan/@@moved),
;     ScrDn (fast/sdx/sdng/sdnc/seof), End KNOWN/UNKNOWN note window,
;     PgUp/PgDn loops, GoLine, WalkMax, CountFull, SeekSoft @@hard.
;     The 3.49 watchdog + @@moved claim gate + ring clamp remain correct
;     for the giant-line desync class.
;   - SAFETY (ScrUp @@moved): guard dec cCnt so a zero-depth rescan
;     cannot underflow the ring depth (harmless on paper but leaves
;     cCnt = 0xFFFF and the next End window walk can note stale slots
;     under valid tags). Same guard on the hot-path dec cCnt.
;   - SAFETY (ScrUp @@upgo): after GoLine re-anchors the top, force
;     vcValid=0 so the following rescan cannot inherit a poisoned ring
;     depth from a prior End/Goto that left partial notes. Prevents a
;     second full-BOF walk on the next Up in the same PgUp burst.
;   - COST: two conditional branches on the cold path only (hot PgUp/
;     PgDn profiles untouched). No change to the 3.48 SEEKBACK or the
;     3.49 progress watchdog.
;   - CLEANUP: version stamp, FILEEND, title strings ride VMIN=50.
;
;
; 3.49 PGUP STUCK ROUND ("El PgUp sigue haciendo cosas raras. Se queda
; clavado. Revisa a fondo toda la navegacion y asegura que es correcto"):
;   - FULL NAVIGATION AUDIT, SECOND PASS: every positioner re-traced on
;     the 3.48 code - ScrUp hit/upslow/upgo/rescan/@moved, ScrDn
;     fast/sdx/sdng/sdnc, the PgUp loop's per-row note, the PgDn 3.19
;     re-anchor, Home/End KNOWN+UNKNOWN (the 3.48 window walk re-derived
;     from WalkMax's @@npop contract: cache[cHead-m] = start(TL-m) - the
;     notes are exact), Goto (the fix-39 honesty test), GoLine,
;     WalkMax, CountFull, the wheel, the drag, RingPaint/DrwCnt/
;     DrwUp1/DrwDn1, and the reader core (SeekSoft/FillBuf/GetByte/
;     RdLine's scanners: every loop advances or exits).
;   - ROOT CAUSE (found by a state-machine simulator over adversarial
;     files, scripts/sim_nav.py): the 3.12 FIXED 8000-LINE SCAN CAP in
;     ScrUp's rescan aborted HONEST scans. With a line LONGER THAN THE
;     4096 DOUBLING CAP above the view, every 512/1024/2048/4096-back
;     pass lands INSIDE that line: the drop-partial eats its rest and
;     lands ON/BEYOND tmpPos (0 lines), so the ladder falls to the BOF
;     pass - which walks > 8000 lines on a deep view. di=8000 then fed
;     @@moved, which landed the 8000th scanned line LABELED curLine-1:
;     curPos ~1000 lines away from curLine, the fill painted a page the
;     status did not name, and @@moved's note walk (di=8000) wrote 64
;     vPos slots under VALID absolute tags with the WRONG starts - the
;     next PgUp/PgDn hit-fetches jumped by the poison. On-screen: the
;     view jumps, the status lies ("Line 8987/9101" at line 7985),
;     further navigation wanders - "hace cosas raras / se queda
;     clavado". Verified in simulation: curLine=8986 with curPos=
;     start(7985), 64 poisoned slots, after FOUR PgUps past a 60000-
;     byte line in a 9101-line file.
;   - FIX (four parts, all in ScrUp's rescan):
;     1. The cap is a PROGRESS WATCHDOG now: every 8192 lines compare
;        curPos against scMark (the pass's starting position). RdLine
;        always advances curPos >= 1 byte per line, so zero progress in
;        a whole window is the ONLY pathology (the 3.12 report's stuck
;        reader) - honest deep scans now COMPLETE and land exactly.
;     2. The ESC poll rides the scan (every 16 lines, WalkMax's
;        convention): a multi-second BOF pass stays interruptible and
;        consumed keys do not leak into Main's poll.
;     3. @@moved CLAIMS the landing only when the scan REACHED tmpPos
;        (curPos >= tmpPos re-tested flag-independently): the watchdog
;        abort, an ESC and the error-as-EOF break all exit through
;        @@scanout instead - curPos restored to tmpPos, AL=0, NO note
;        walk. The ring keeps the scanned starts (harmless: every
;        fetch validates the tag).
;     4. The note walk is CLAMPED to the ring (64 entries): entries
;        deeper than 64 are stale pushes, a >65535-line scan would wrap
;        DI, and the walk is bounded at 64 iterations (~2 us on an
;        8086). The clamp lands the same notes the aliased full walk
;        converged to - the last write per slot is the SMALLEST back,
;        which is always a clean entry (verified: the si/tag walks
;        climb/descend in lockstep, so the final (slot,tag,start) is
;        self-consistent for ANY di).
;   - COST: the watchdog is a test-and-branch per 8192 lines (zero on
;        the hot path: a normal 512-back rescan scans ~14 lines); the
;        ESC poll is a test-and-branch per 16 lines (the scan only;
;        KeyAvail was already in the instruction set of the walks);
;        scMark is 4 bytes of BSS. Normal PgUp profiles are untouched:
;        the 3.48 hot paths never reach the changed code.
;   - ALSO STANDS: the 3.48 End window notes re-derived and kept
;     (WalkMax pops the EOF ghost on a real end, so cache[cHead-m] =
;     start(TL-m) exactly as the walk assumes); CountFull zeroes cCnt;
;     the STDIN ring-base check is strict (jb, not jbe); the Goto
;     cache-read gates on cCnt >= linesVis+1 by construction. The hex
;     PgUp stays pure arithmetic; the wheel and the drag untouched.
;   - VALIDATION: scripts/sim_nav.py (NEW - a faithful state-machine
;     model of file-mode text navigation: the 64-entry cache ring,
;     the 64-slot vTag/vPos notes, SeekSoft block economics, RdLine
;     line semantics, the End KNOWN/UNKNOWN paths, Goto, GoLine,
;     WalkMax, CountFull, DrwCnt/DrwUp1/DrwDn1 note effects, paints
;     after every moved key) fuzzed over 16 file families x 6 seeds x
;     300 keys each = 96 cases, 28800 keys: ZERO desyncs, ZERO poisoned
;     notes, ZERO work explosions with the 3.49 rules; the pre-fix
;     model reproduced the desync+poison on giant_deep deterministically.
;     scripts/verify_349.py (the full 3.48 battery + the watchdog,
;     @@scanout, the @@moved claim gate and the clamp rules).
;
; 3.48 TEXT PGUP ROUND ("Ahora es en modo texto que el PgUp hace parones.
; Revisa todas las navegaciones a fondo"):
;   - FULL NAVIGATION AUDIT: all positioners re-read for what they leave
;     behind (vTag/vPos notes, cCnt, curPos): ScrUp/ScrDn (note chains
;     verified row by row), PgUp/PgDn (the 3.27 note + the 3.19 re-anchor),
;     Home, End (KNOWN/UNKNOWN/ESC/resume), Goto/WalkMax (wNote), DoSearch
;     (srPos landing + per-line notes), GotoBm (GoLine), the scrollbar
;     drag (GoLine per row), the wheel (ScrUp/DrwUp1). Verdict: every
;     positioner notes its landing, EXCEPT End - see below.
;   - ROOT CAUSE 1 (per-page DOS storm): SeekSoft @@hard re-anchored the
;     block AT the target (bBase=curPos, bLen=0). After every refill the
;     block base sat ON the view top, so the next PgUp's 23 rows walked
;     BACKWARD below bBase with the block dead (bLen=0 until a read):
;     23-24 INT 21h AH=42h seeks + one 12 KiB refill PER PAGE, while PgDn
;     rode @@empty and walked forward at zero DOS. On slow media that is
;     the paron; on any box it is 20-30x PgDn's per-page DOS work.
;     FIX: @@hard anchors the refill SEEKBACK (=4096) bytes below the
;     target (clamped at BOF) and MATERIALIZES it immediately (FillBuf;
;     bIdx = curPos - base). One refill now covers ~4 text pages of
;     up-scroll, the burst's rows are pure arithmetic, and ScrUp's 512-
;     back rescan (which seeks below the top) lands INSIDE the block -
;     zero DOS. Same total read volume, one call earlier; PgDn untouched
;     (its crossings ride @@empty, which still anchors the exact end).
;     Register contract unchanged (AX/DX/BX clobbered, CX pushed; FillBuf
;     inside the push cx/pop cx window). bIdx <= SEEKBACK < BUFSZ and
;     bLen >= bIdx always (curPos <= fileSize).
;   - ROOT CAUSE 2 (the End page hole): End noted only the landing top T
;     and T-1 (from the tail walk's ring). PgUp validates slot(T-1) going
;     UP, so rows 2..23 found STALE slots and each fell to ScrUp's
;     512-back exact rescan - ~300 extra parses + up to 23 out-of-block
;     seeks for ONE page, after EVERY End. FIX: the KNOWN-path notes are
;     one ring walk now, noting the ABOVE window T-N..T-1 (N =
;     min(linesVis, CACHE_SZ-linesVis, cCnt-linesVis), gated on
;     cCnt > linesVis) plus the landing top itself (the next PgDn's
;     re-anchor validates it). End -> PgUp#1 is fully hot.
;   - ROOT CAUSE 3 (the rescan storm, found by the cost model): the
;     burst's own note covers slot(curLine), but the NEXT row validates
;     slot(curLine-1) - only the paints ever wrote there (the view BELOW
;     the top), and their notes alias away after two bursts. Outside the
;     paint-noted neighborhood EVERY PgUp row fell to the 512-back
;     rescan: ~23 rescans (~300 parses) per page forever. FIX: ScrUp's
;     @@moved now notes the scan window it just parsed (the ring holds
;     the scanned starts in order): each rescan pre-notes the next ~12
;     rows, so the chain is self-sustaining and the rescan settles at ~1
;     per 13 rows - in-block, zero DOS after the SEEKBACK fix.
;   - ALSO STANDS: the per-burst entry rescan (slot(T-1) is one line
;     above anything any painter notes) stays - 1/burst, in-block.
;     Down/PgDn/Home/Goto/search/bookmarks/drag were and stay hot.
;   - FOUND AND FIXED WHILE AUDITING (the intermittent paron): the old
;     T-1 note read cache[si-4] with si = ((cHead-linesVis) mod 64)*4 -
;     at ring index 0 that addressed cache-4 = bBuf's LAST FOUR BYTES.
;     ~1/64 of End presses then noted bBuf garbage as T-1's start under
;     a VALID tag: the first Up fetched it, SeekSoft'd mid-file (or past
;     EOF), and the next slot-stale rescan anchored on the junk - tmpPos
;     beyond EOF ran the 8000-line scan cap (~4 s). The walk now wraps
;     the ring index properly.
;   - FOUND AND FIXED (gate poison, 3.30 class): the notes' depth gate
;     was .if (ax || dx) with AX:DX = proven-linesVis - but KNOWN's
;     GET32 curLine,cx,dx had already overwritten DX with high(curLine).
;     A >=64K-line file whose tail walk proved < linesVis+1 lines passed
;     the gate on DX alone and noted STALE ring entries under valid
;     absolute tags. The gate is .if (cCnt > linesVis) now: cCnt IS the
;     walk's pushed depth (every line pushed since mov cCnt,0), and the
;     notes must stay inside the ring window [cHead-cCnt..cHead-1].
;     UNKNOWN's cfPos resume with
;     a short tail pass now also lands in the shallow branch (the old
;     skip left curPos on the walk frontier: the fill parsed a page
;     BELOW the status line) and GoLine walks to CX:DX exactly.
;   - ALSO STANDS: the per-burst entry rescan (slot(T-1) is one line
;     above anything any painter notes) stays - 1/burst, in-block.
;     Down/PgDn/Home/Goto/search/bookmarks/drag were and stay hot.
;   - VALIDATION: scripts/verify_348.py (the full 3.47 battery + the
;     SeekSoft @@hard shape rules + the End page-walk rules + the @@moved
;     scan-window note rules + a text navigation DOS-call model: mid-file
;     PgUp x24 and End->PgUp, before vs after).
;
; 3.47 REVIEW ROUND ("revisa el codigo completo a fondo; a ver si hay
; mas errores, regresiones o optimizaciones que podamos aplicar"):
;   - RETRACTED (3.46's "FOUND, NOT CHANGED" bullet, marked in place
;     above): DoSearch, AskSrch and GotoBm were ALREADY hex-gated -
;     DoSearch answers AL=0 on (!isFile || !srValid || hexMode) (3.42),
;     AskSrch refuses the prompt outright in hex (3.42), GotoBm
;     addresses rows directly (fix 177). The 3.46 audit grepped the
;     CALL sites (the srValid guards in Main) and missed the gates
;     inside the procs. No code was needed.
;   - FULL PASS, NO NEW BUGS: all 29 Main cases re-read (the horizontal
;     scrolls and wrap carry !wrapOn && !hexMode gates; Goto's 3.42
;     direct row jump re-verified: typed-0, the 65536 pair test, the
;     1-based decrement, the last-row clamp and CMP32J's no-repaint);
;     bookmarks are symmetric (SetBm stores the row, GotoBm lands on
;     it without a walk); the search layer (AskSrch prompt, DoSearch
;     repeat/abort, srPos landing) is hex-safe end to end; ScrUp/ScrDn
;     hex branches are pure arithmetic; DrwUp1/DrwDn1 slides re-derived
;     (REP count = (linesVis-1)*rowLen bytes, backward/forward, hot
;     slot = (curLine+linesVis-1) mod ringN, cold fills tag
;     curLine+(linesVis-CX), wDest=lBuf restored on the single exit);
;     DrwCnt's self-heal anchor and proven-rows totLines growth; DrwBar
;     (divisor >= 1 guaranteed by the branch, unsigned MUL/DIV, the
;     3.41 column-byte probe); DrwSt (percent divisors never #DE, the
;     bottom->100 rule eofSeen-guarded); PopUp/PopAsk/AskPaint
;     (SaveBox/RestBox pairs balanced - the battery models them, caret
;     shown/hidden symmetrically, fix 186/188 bounds); HexRow/HexB/
;     HexDraw (EOF pad, visCols-74 tail, BLKCP fast path, hFull
;     invariant kept by every SeekSoft); SeekSoft/GetByte/FillBuf
;     (bBase/bLen/bIdx invariants, @@empty's advance-before-zero);
;     RdLine's SWAR scanners and CountFull's hard re-anchor (the
;     3.12 skip-the-buffered-tail rationale); Done restores the ring,
;     the Break latch, the svType-guarded typematic pair (the standing
;     constraint), \^C and the handle; DetectBinary's 512-byte probe
;     fits hxBuf (2.02b sizing).
;   - OPTIMIZATIONS CONSIDERED AND REJECTED (documented so no future
;     round re-litigates): (a) inlining HexB into HexRow's loops -
;     ~460 call/ret pairs per 23-row frame, ~10-15% of the paint on an
;     8086, but fix 187 is a CRASH HISTORY in exactly this area (a
;     local @@hexb inside a "uses" body expanded its ret into stack
;     corruption and re-ran Init); the risk outweighs the win.
;     (b) hoisting ScrDn hex's (curLine+linesVis)*16 < fileSize test
;     out of Main's PgDn loop - ~600 cycles per PgDn on an 8086 (~2%
;     of the frame) against ScrDn's per-call AL contract that feeds
;     or moved,al. (c) skipping HexRow's per-row SeekSoft inside
;     HexDraw's sequential loop - SeekSoft clears hFull, and a stale
;     unget byte would leak into the next row's first cell; the
;     in-block rewind already costs ~30 cycles. The hex PgDn profile
;     stays: 23 arithmetic ScrDn + one streaming HexDraw + ~1 refill
;     per 33 screens.
;   - VALIDATION: scripts/verify_347.py (the full 3.46 battery + the
;     retraction assert). All checks pass.
;
; 3.46 HEX PGDN ROUND ("en Hex haciendo PgDn hace parones, por ejemplo
; en la linea 3312. Haciendo PgUp o Dw no pasa"):
;   - ROOT CAUSE: Main's PgDn re-anchor (the 3.19 block) ran in HEX
;     mode. There curLine is a HEX ROW and the vTag ring holds TEXT
;     line tags, so the validate could only MISMATCH -> @@pdwlk ->
;     GoLine - and GoLine ALWAYS walks FROM BOF (CLR32 curPos at
;     entry), parsing text lines 0..curLine PER PgDn. The cost grows
;     with depth: trivial at row 100, seconds by row ~3312 (the
;     report). PgUp never ran the block (its per-iteration note is a
;     cheap in-memory store) and Down goes through DrwDn1's one-row
;     slide - exactly the reported asymmetry.
;   - FIX: the PgDn re-anchor is !hexMode now, and the PgUp note too
;     (ScrUp's hex branch never reads the ring - the notes were pure
;     waste, 23 stores per hex PgUp). Hex PgDn = 23 arithmetic ScrDn
;     + a streaming HexDraw: no DOS call at all until the 12 KiB
;     block edge, then ONE sequential refill per ~33 screens - the
;     same profile PgUp already had.
;   - WHY SAFE: the hex paint is row-offset driven - HexRow derives
;     (curLine+bp)*16 itself, SeekSofts to it and OVERWRITES curPos
;     per row, so nothing downstream ever read the re-anchored curPos
;     in hex. The fetched/validated state was dead on arrival. Text
;     mode is untouched (the gate only adds !hexMode) and STDIN keeps
;     its isFile gate; the hex toggle (23h) still clears cCnt/vcValid
;     on both sides, so no stale row-tag can leak into text mode.
;   - FOUND, NOT CHANGED -> RETRACTED BY 3.47 (the audit was wrong):
;     DoSearch, AskSrch and GotoBm were ALREADY hex-gated (3.42/177);
;     the 3.46 grep saw only the call sites' srValid guards. See the
;     3.47 note below for the full pass.
;   - VALIDATION: scripts/verify_346.py (the full 3.45 battery + the
;     hex-gate asserts + the from-BOF walk-cost model of the fix).
;
; 3.45 HARDENING ROUND ("revisa los cambios que has hecho, que sean
; correctos, que no rompan nada y que sean optimos, porque hay varias
; optimizaciones a aplicar" - SMARTPP 2.61 pass over the source):
;   - SMARTPP's P13 "unreachable" (the 6 lines it deleted in its output)
;     is a FALSE POSITIVE on every hit: its flow model treats HLT as a
;     terminator and drops the unlabeled fall-through up to the next
;     label. On a DOS box HLT RESUMES at the next instruction when the
;     IRQ lands (key IRQ1, mouse packet IRQ12/4, timer tick) - the
;     fall-through IS the wake path, and all three are required:
;       * Main's jmp @@poll: without it a timer-tick wake falls straight
;         into ReadKey on a possibly-empty ring, and the idle mouse poll
;         stops while a key is waited for;
;       * ReadKey's jmp @@rk: without it a timer-tick wake pops a
;         PHANTOM key from an empty ring - the exact 2.13-freeze class
;         the 2.14 comment warns about;
;       * the drag wait's mov ax,3/int 33h/test bl,1/jz: without it the
;         release is never seen and garbage DX feeds the row mapping.
;     Assembling SMARTPP's 14031-line output would have shipped all
;     three breakages. Each wake path now carries a label (mwke/dwke/
;     rwke: a label stops P13's dead zone at zero bytes and zero
;     cycles), so the pass reports 0 rewrites and the pre-processor is
;     safe to run ahead of the assembler.
;   - P8 applied at source: the AT probe's or bx,bx is now test bx,bx
;     (same ZF/SF flags, no write-back; the only P8 hit in the whole
;     14037-line pass).
;   - Re-review of the 3.43/3.44 rounds found no other issues: Done
;     still restores svTyp under the svType guard on both exit paths
;     (the standing constraint), the hex slide keeps the 2.02f EOF pad
;     and the 3.23 visCols tail rule, dragRow is parked fresh per
;     click, ReadKey/@@poll keep the raw-jnz polarity-safe form.
;
; 3.44 HEX VIEW ROUND ("haz vista hex: HexDraw hace un seek+lectura POR
; fila; un PgDn en un volcado grande = 23 seeks; ventana de bloques =
; cambio moderado, gran ganancia"):
;   - CORRECTED PREMISE (measured, scripts/sim_hex_reads.py): the "23
;     seeks" were 23 SeekSoft CALLS per paint, not DOS seeks - since the
;     2.02f fast path every hex row reads through the SAME 12 KiB block
;     engine the text walk uses (SeekSoft in-block = pure arithmetic,
;     GetByte/FillBuf refill once per BUFSZ). A PgDn in a 10 MB dump pays
;     ZERO INT 21h calls; 100 PgDn pay 3 refills (one per 12 KiB
;     boundary). No second hex block buffer was added: it would be dead
;     code against the no-dead-code standing rule.
;   - APPLIED (the hex perceived-performance win that DID exist - screen
;     speed): a single Down/Up in hex mode repainted ALL 23 rows through
;     HexDraw (23 address fields + 23x48 hex cells + 23x16 ASCII cells,
;     each row with its SeekSoft and block copy) while the text path
;     slid 22 rows and painted ONE. The per-row body is now HexRow
;     (HexDraw = ES setup + 0..linesVis-1 loop) and DrwUp1/DrwDn1's hex
;     branch is the hex twin of the text slide: one backward/forward REP
;     moves the 22 unchanged rows in video RAM, HexRow paints the single
;     new row (bp 0 / linesVis-1). Per keypress: ~1.700 VRAM writes and
;     ~25.000 8086 cycles less; the burst path still takes one full Draw
;     per burst (3.43 coalesce), which is the minimum work for N rows.
;   - Standing constraint intact: Done still restores the saved typematic
;     delay/rate pair (svTyp) on both exit paths; HexRow keeps the
;     2.02f EOF-pad and the 3.23 visCols-74 tail cell rules.
;
; 3.43 PERCEIVED-PERFORMANCE ROUND ("como se puede mejorar el rendimiento
; percibido por el usuario - velocidad a pantalla, respuesta del teclado,
; todas las ideas; aplicar las sencillas"):
;   - FIXED (keyboard, THE big one - key-repeat coalescing): the BIOS ring
;     holds up to 15 queued keys, but EVERY queued key paid its own repaint:
;     a held Down slid 22 rows + repainted bar + status per repeat, a held
;     PgDn ran 23 ScrDn calls AND a full 23-row repaint per repeat, held
;     Left/Right repainted the whole page per column. Holding a key scrolled
;     at PAINT speed, not at parse speed - on an 8088 the paint dominates.
;     Main now drains the repeats of the SAME scan code before painting
;     (KeyAvail peek + ReadKey pop + re-dispatch), counts them in the new
;     repCnt byte and paints ONCE: exactly one move still takes the cheap
;     DrwUp1/DrwDn1 single-row painter, N moves take one full Draw - which
;     rides the view cache the ScrUp/ScrDn loop kept coherent (RingPaint:
;     zero re-parses). The paint is deferred only while the head of the ring
;     is literally this key: any other key (or an empty ring) paints at once,
;     so pop-ups, dialogs and ESC behave exactly as before. ESC can never
;     coalesce (its case jumps to quit) and End's own ring flush makes a
;     queued End re-enter CountFull no more than it already did.
;   - FIXED (mouse trails, both builds): DrwUp1/DrwDn1/ShowProg painted
;     video RAM while the pointer sprite was visible - Draw hides it (AX=2)
;     and shows it (AX=1), the three partial painters did NOT: the slide and
;     the row writes overwrote the sprite cells, the driver's save area went
;     stale and the next movement restored pre-repaint junk over the text
;     (the classic direct-VRAM mouse trail). All three now hide/show like
;     Draw (guarded by mPres: no driver, no calls).
;   - NEW (scrollbar drag): a click jumped once and the wait loop ignored
;     the mouse - the thumb did not follow a drag. The wait loop now polls
;     INT 33h, clamps the row to 0..linesVis-1 (a drag past the bar's ends -
;     title row, status row, off-screen - maps to the first/last thumb row;
;     the old click guard only ever took dx 1..linesVis) and re-runs the
;     exact click mapping (MAPROW + GoLine/Draw, or MAPROW + Draw in hex)
;     when the row changed. The wait also SLEEPS in hlt now - the packet's
;     own IRQ12/IRQ4 wake serves it at once and the 18.2 Hz timer tick
;     keeps it alive (a pure polled driver rides the tick): holding the
;     button no longer burns a full core.
;   - The old "no travel" click exits (dump fits / file fits) now wait for
;     the release inside the loop instead of returning to Main and being
;     re-polled every tick: same result, one code path, and the release is
;     still instant (the button packet's IRQ).
;   - NOT APPLIED (reported for a decision): retrace-synchronized VRAM
;     writes (CGA snow) - costs visible speed on EGA/VGA and needs a video
;     adapter probe plus a second code path; a full double-buffer blit of
;     Draw (kills the paint sweep) - costs a 4 KiB copy per repaint and a
;     second screen buffer; mouse-wheel acceleration; live search-as-you-
;     type in PopAsk. All are non-trivial against the current 64 KiB budget.
;
; 3.42 EXHAUSTIVE LINE-BY-LINE ROUND ("analiza a fondo, linea a linea;
; corrige errores; elimina codigo muerto; simplifica; optimiza"):
;   - AUDIT SCOPE: every proc and macro re-read end to end; the static
;     battery (per-procedure reachability walk, write-only/read-only
;     classification of every state variable, dangling @@-target check,
;     proc/macro/equ/data reference counts, RdLine CX read/write trace)
;     reports ZERO unreachable instructions, ZERO dead state and ZERO
;     unreferenced definitions (BMEMTOP/BSSPAD/FILEEND/svSpare are
;     deliberate: the RAM-top marker, the alignment pad, the image
;     stamp, the even-alignment pad). Push/pop balance and the register
;     contracts (GoLine's CX:SI, WrCntRow's AX/CX/SI/DI, FillBuf's
;     "saves nothing", SeekSoft's CX, RdLine's uses list) re-verified
;     at every cross-call site.
;   - FIXED (Main idle, UX + size): the fix-81 mod-8 mouse throttle
;     polled the mouse 2.27 times/second under the 3.39 hlt idle - the
;     throttle was designed for the 100%-CPU spin (a pass cost
;     microseconds; now a pass IS one timer tick). A static scrollbar
;     click or wheel event waited for its own IRQ12 wake, missed the
;     mod-8 window and then polled up to 7 ticks later: <= 385 ms of
;     dead time on both builds. The throttle is GONE (inc idleCnt /
;     test idleCnt,7 / jnz @@nom): EVERY idle pass polls, and the
;     click's own IRQ12 wake serves it in the same pass (<1 ms).
;     INT 33h AX=3 at 18.2 Hz costs ~0.2% of an 8088. idleCnt is
;     retired (a pad byte keeps the word block below even-aligned):
;     -12 code bytes, both builds.
;   - FIXED (Goto, off-by-one): the typed-0 check tested ONLY AX of the
;     32-bit DX:AX AtoU32 returns. A typed 65536 (or 131072, ... - any
;     value with AX=0, DX>0) was misread as "typed 0": the 1-based
;     decrement was skipped, so the walk limit AND SET32 curLine used
;     the raw N and the view landed ONE LINE BELOW the request. The
;     missing "test dx,dx / jnz @@gd0" rides between the two words'
;     checks; +4 bytes.
;   - FIXED (G in hex view): case 22h had NO hexMode guard - G walked
;     the BINARY's CR/LF lines (RdLine), landed curLine wherever that
;     walk broke off and HexDraw painted a hex row nobody asked for
;     (a typed row past the text-line count: a wrong row or a blank
;     dump). Hex rows need no walk (HexDraw seeks per row - the
;     scrollbar's 3.41 MAPROW note), so G in hex mode now jumps
;     DIRECTLY: 1-based N -> 0-based row, clamped to the dump's last
;     row (HEXROWS), the typed-0 rule and CMP32J's no-repaint
;     "already there" kept. ~+107 bytes on the 8086, ~+94 on the 386.
;   - FIXED (search in hex view): the seven prompts (F/S/`/^/'/v) and
;     the F3/F9 repeats scanned TEXT lines in hex mode - the match's
;     text line number repainted an unrelated hex row. AskSrch now
;     answers AL=0 BEFORE the prompt and DoSearch's entry guard gained
;     hexMode (the F3/F9 handlers call it directly). The pattern stays
;     armed for the next text session. +17 bytes both builds.
;   - FIXED (h-scroll in hex view): Left/Right/Ctrl+Left/Ctrl+Right
;     moved hPos, repainted (a NO-OP - HexDraw ignores hPos, so a
;     Right press froze the 8088 for a full 23-row re-seek and repaint
;     with no visible change) and the status showed a bogus "C n".
;     All four cases now require !hexMode (the fix-233 wrap rule:
;     "a toggle that changes nothing on screen does not repaint").
;     +7 bytes per case, both builds. hPos is always 0 in hex (case
;     23h clears it on the toggle), so the guards also future-proof
;     the Left-at-zero no-op.
;   - SMALLER (Draw): the hex/text branches' shared DrwBar/DrwSt tail
;     is emitted once - 6 bytes less, identical call order.
;   - DEAD CODE (RdLine entry): the capacity load (mov cx,LBUFCAP /
;     wrapOn -> visCols) was never READ - CX is rewritten at @@sloop
;     (mov cx,wDest + the stride) and the slow path caps via SI since
;     3.23 - 14 code bytes of dead stores on both builds. Fix 226's
;     wrap-cap comment moved to where the cap lives (@@slowin's SI).
;   - SMALLER (LoadFirst): the capture note loaded totLines 4x per
;     line (BX, SI, AX, DX); ONE AX/DX pair now feeds the vTag store,
;     the slot index and SLOTPTR's AL - 6 bytes less on the 8086 (5 on
;     the 386) and 2 memory reads less per captured line.
;   - SOURCE (RdLine): the redundant inner "if USE386" pairs around
;     PADSW/PADFW (their outer blocks already gate them) are gone -
;     zero code bytes, two fewer nested conditionals to keep in sync.
;   - Sizes (pending assembly - no ASMC here): net ~+118 code bytes on
;     the 8086, ~+106 on the 386. The two hex-mode semantic fixes cost
;     ~+130; the cleanups recover -38 (-12 idle, -14 RdLine, -6 Draw,
;     -6 LoadFirst) and the Goto DX test adds +4.
;
; 3.41 DEAD-CODE + IDLE ROUND ("revisa a fondo si hay codigo o variables
; muertas; simplifica y optimiza para 8086/386"):
;   - AUDIT RESULT: a conservative per-procedure reachability walk (every
;     HLL construct and both USE386 branches modeled, jump targets resolved
;     including the @@-label pairs that repeat across the two CPU branches)
;     found ZERO unreachable instructions; a read/write classification of
;     every state variable found ZERO write-only and ZERO read-only state
;     (the 3.38 "13 dead slots are gone" cleanup stays true). All 55 procs
;     and 35 macros are invoked. The only true dead code was two jumps to
;     the label on the very next line:
;       * ShowProg: "jmp @@cells" over "@@cells:" - the tail of the 3.26
;         merge whose @@calc marker was already retired; the jump fell
;         through to its own target (2 code bytes on both builds).
;       * ScrDn: "@@sdnp: jmp @@sdni" - a one-jump stub; the single jne
;         that aimed at it now aims at @@sdni directly (2 code bytes).
;   - DrwBar BUG FIX (3.01 regression, both builds): the short-total
;     single-thumb-cell pin executed "add di,bx" AFTER the probe
;     "mov bl,eofSeen / or bl,hexMode" had eaten BL - BX held BH:BL =
;     BH:00 (eofSeen and hexMode are 0 on this path or the jnz above
;     would have fired). At 80 columns BH = 0, so the cell painted at
;     ROW 1, COLUMN 0 - over the LEFT BORDER - instead of the scrollbar
;     column, on every load of a file bigger than one page (the exact
;     state the pin exists for); at 132 columns it painted two cells
;     left of the rail, over the last text column. 3.01 made this path
;     reachable (its own comment: the pre-3.01 jz "always jumped to @@f"),
;     so the pin had been mispainted since. THE FIX: the probe now rides
;     AL - dead on every path past the "ja @@bar" branch - so BX keeps
;     the column byte: the pin is correct AND @@f's documented BL-rebuild
;     ("bl was eaten by the eofSeen/hexMode probe") is GONE - 11 bytes
;     less on the 8086 build, 10 on the 386.
;   - DrwBar @@bar: the column offset now rides ONE push/pop pair instead
;     of the rebuild after the DIV (the divisor and the column share BX
;     on the 8086 build, which is why the rebuild existed): 9 bytes less
;     on the 8086, 8 on the 386, and ~10 instructions less per frame.
;   - ReadKey (the pop-up wait: F1/F10/info/PopAsk) now SLEEPS like Main's
;     3.39 poll: "int 28h / hlt" instead of the 100%-CPU INT 28h spin.
;     The key's own IRQ1 wakes the halt (the BIOS handler's IRET returns
;     past it), the timer tick keeps INT 28h at 18.2 Hz for TSRs, IF=1
;     invariant unchanged (no cli anywhere). A key arriving DURING the
;     INT 28h pass waits out the next wake (<= 55 ms) - the documented
;     price of sleeping, imperceptible in a modal prompt. The drag wait
;     in MousePoll stays a spin (button state rides the driver, not
;     IRQ1).
;   - Init: ONE scrCols load now feeds rowLen, visCols AND the cell-
;     budget DIV (the three 3.25 loads were two memory reads more); the
;     width parks in CX across the block. 6 bytes less on the 386, 4 on
;     the 8086.
;   - Sizes: ~27 code bytes less on BOTH builds (before the version
;     strings), one hlt added. Behavior changes: the two dead jumps are
;     invisible; the thumb pin lands on the scrollbar column; pop-ups
;     idle at tick rate.
;
; 3.40 KEYBOARD RESTORE TRUST ROUND (the "1/32 + long delay after exit"
; report - 3.38's fix invalidated on real BIOSes):
;   - REPORT: "I tested 3.39 and the keyboard repeat rate slowdown bug is
;     still there on both 4VIEW.COM and 4VIEW386.EXE. Upon exiting system
;     keyboard delay is very long and repeat rate is slowest possible
;     (1/32 where 32/32 is fastest repeat rate)." Delay code 3 (1000 ms)
;     + rate code 1Fh (2 cps; MODE CON's RATE=1) is the WORD 031Fh - and
;     031Fh is exactly what a non-get AH=03h call can leave in BX while
;     passing 3.38's sanity check.
;   - ROOT CAUSE: 3.38 "read the user's pair with INT 16h AH=03h AL=06h
;     and restore it" trusts a function that exists on NEWER PS/2s ONLY
;     (RBIL B-1603: "06h get current typematic rate and delay (newer
;     PS/2s)"; "use INT 16/AH=09h to determine whether some of the
;     subfunctions are supported"). On every other machine the call is
;     UNDEFINED, and there are three non-get behaviors:
;       * IGNORED (SeaBIOS' handle_16XX warns and no-ops AH=03h whole;
;         most AT-class clones dispatch only AL=00h..05h): BX keeps the
;         pre-load 010Ch - svTyp = the factory pair, the exit restore
;         went to 500 ms / 10.9 cps (the pre-3.38 complaint class);
;       * ECHOED (hostile "ANY AH=03h is a set-from-BX" machines - the
;         1984-AT model 3.38 assumed): same as above;
;       * MANGLED - the class 3.38's sanity check was built for and
;         MISSED: a get that answers from an uninitialized or query-
;         failed 0FFh byte (a keyboard RESEND/overrun response, an
;         unwritten CMOS or RAM scratch cell) splits it as
;         BH = 0FFh >> 6 = 3, BL = 0FFh AND 1Fh = 1Fh - the pair
;         (1000 ms, 2 cps), which PASSES the BH <= 3 / BL <= 31 range
;         check (as would any junk 0000h..031Fh). svTyp then held
;         031Fh and Done programmed it faithfully: the exact reported
;         exit state, on both builds (the code path is shared).
;         3.38's claim "the sanity check turns any other junk into the
;         default" was true only for junk that FAILS the check - the
;         worst junk lives INSIDE it.
;   - FIX (restore ONLY ON PROOF): Init now validates the get with a
;     READ-BACK instead of range-checking its answer:
;       1. get once, BX pre-loaded 010Ch (a hostile set programs the
;          factory pair - what we would restore anyway; never garbage):
;          the return parks in svTyp as the CANDIDATE original pair;
;       2. set 0000h - the 30 cps speed-up itself, unchanged;
;       3. get again, BX pre-loaded 0001h (a hostile set programs
;          250 ms / 29.9 cps - the speed-up's own neighborhood; an echo
;          returns 0001h, not the proof);
;       4. the get is trusted ONLY when it returns EXACTLY 0000h - the
;          pair the set just defined. A real get MUST; every non-get
;          class above fails it. The parked candidate is re-validated
;          (BH <= 3, BL <= 31 - now provably a real answer, and it also
;          catches the swapped-halves junk class whose probe happens to
;          read back 0000h), and only then svType=1 arms Done's restore.
;     With NO proof svType stays 0 and Done restores NOTHING: the
;     exit state is whatever pair the session itself last programmed
;     (the speed-up pair on every class but the 1984-AT model, whose
;     trailing probe re-programs AL's own byte 06h = 20 cps / 250 ms)
;     - never a junk restore, and every session-programmed pair lies
;     in the 0000h..010Ch window (250..500 ms, 10.9..30 cps). Machines
;     with a real get keep 3.38's behavior exactly (their own pair
;     back at exit). The one class that loses the restore is a REAL
;     get whose user pair IS the pre-load 010Ch (probe 1 returning the
;     pre-load is indistinguishable from an echo): they exit at
;     30 cps - a benign gift, never a slowdown.
;   - BOUNDED SIDE EFFECTS by construction on ALL classes: the only
;     AH=03h calls are the two probes and the set, and every hostile
;     interpretation of each lands within 0000h..010Ch = 250..500 ms,
;     10.9..30 cps. No path can program a delay above 500 ms or a rate
;     below 10.9 cps any more (3.39's single trusted get could program
;     1000 ms / 2 cps through the same door).
;   - Done's restore call is unchanged (AX=0305h, BX=svTyp, guarded by
;     svType); svTyp's data comment updated; the \^C flag, Break latch
;     and ring-flush restores of 3.38 are untouched.
;   - VALIDATION: scripts/test_kbd_restore.py models the new decision
;     logic against ten BIOS classes (real get, set-only, no-op,
;     echo-from-BX, 1984-AT AL-as-byte, FFh-split junk with/without a
;     working set, swapped-halves junk, zero-return junk, XT gate) x six
;     user pairs and asserts per run: every programmed pair stays within
;     250..500 ms and 10.9..30 cps, the exit state equals the user's
;     original pair whenever it is provable, and NO class exits slower
;     than the AT factory pair (and never the reported 1000 ms / 2 cps).
;     66/66 (60 model runs + 6 regression checks where 3.39's bare trust
;     is shown to reproduce the (3,1Fh) exit on the junk class). (No
;     ASMC in this environment:
;     source-level verification only - assemble -0/-3 and run the usual
;     battery before shipping.)
;   - AUDIT: the 3.39 HLT idle loop re-read (KeyAvail/ReadKey/EatEsc,
;     the wake cadence, the INT 28h/mouse cadence, the IF=1 invariant,
;     no cli anywhere - the halt wakes on any unmasked IRQ), Main's
;     whole key switch, the walkers (GoLine/WalkMax/CountFull + CFEND's
;     3.36 contract + the 3.37 fused notes), SeekSoft/FillBuf/GetByte/
;     RdLine, the painters and pop-ups, search/print/info/hex,
;     bookmarks, AtoU32/U2A32 and the buffer-size audit of the fix-115
;     BSS chain (fName 65, tBuf 264, hxBuf 512, infoBuf 560, popSave
;     24 rows, svScr 12672): NO further defects found. The one known
;     imperfection is documented, not a defect: a key arriving DURING
;     the idle pass (the INT 28h chain or the mouse poll) now waits out
;     the next HLT wake (<= 55 ms, one timer tick) instead of being
;     seen when the pass ends - the price of sleeping instead of
;     spinning, imperceptible next to the chain's own duration.
;   - Sizes: pending assembly (no ASMC here); expect ~+60 code bytes
;     (the extra get call + the proof test) over 3.39's 15.814 / 14.520.
;
; 3.39 KEYBOARD RESPONSE ROUND (the "BDA or ports" question, answered):
;   - The hot path was already optimal: keys are read DIRECTLY from the
;     BIOS ring (segment 0, 41Ah/41Ch + 0x400) - never INT 16h, which
;     costs a full interrupt dispatch + register save per call. KeyAvail
;     is 7 instructions (~14 clocks on an 8088); INT 16h AH=01 would be
;     300-1000. ReadKey/EatEsc are likewise direct and branchless.
;   - PORTS (60h/64h + own INT 09h) REJECTED, on numbers and risk: the
;     BIOS INT 09h handler runs at IRQ time ANYWAY (unless we mask IRQ1
;     in the 8259 and become the only consumer); owning it means a
;     scan-code translation layer (make/break, shift state, E0-prefixed
;     extended keys, 8042 quirks across clones) replacing a layer that
;     is already paid for and runs in PARALLEL with the main loop. The
;     latency saved is the handler's ~100-500 us - under the 33 ms
;     typematic period and invisible. What WOULD change: the walk-abort
;     architecture (KeyAvail polls the ring per 32 KiB) would need its
;     own ring - a keyboard-layer rewrite for no user-visible gain.
;   - THE REAL WIN (implemented): the idle loop SLEEPS. It used to spin
;     (KeyAvail + INT 28h + mouse/8, 100% CPU, forever); a key arriving
;     DURING the INT 28h chain waited for TSRs and the mouse poll to
;     finish before @@poll looked again. Now @@nom executes HLT: the
;     CPU stops until ANY unmasked interrupt, and the key's own IRQ1
;     wake returns (after the BIOS INT 09h IRET) to the instruction
;     after the HLT - the key is dispatched the moment the BIOS handler
;     queues it. Worst-case latency: IRQ handler time alone, no longer
;     "finish the idle pass first". Idle CPU: 100% -> wake passes only
;     (timer tick 18.2 Hz keeps INT 28h alive for TSRs at 18.2 Hz, mouse
;     still every 8th wake). IF=1 invariant documented (no cli anywhere;
;     with IF=0 a halt would hang forever). HLT is 8086-native (2 clocks
;     on the -0 build) and 386-safe on the -3 build.
;   - KeyAvail's AX return (the peeked key word) kept: CountFull and
;     the search drain compare it against the ESC scan (cmp ax,011Bh) -
;     the load is contract, not waste.
;   - The drag wait (@@wr) and the walk loops stay SPIN by design:
;     mouse button state and per-32KiB abort checks are not IRQ1 events.
;   - Sizes: -0 15.814, -3 14.520.
;
; 3.38 KEYBOARD MANAGEMENT ROUND (full audit + the missing restores):
;   - AUDIT: KeyAvail/EatEsc/ReadKey all read the BIOS ring DIRECTLY
;     (segment 0 offsets 41Ah/41Ch + 0x400, branchless ring wrap) - no
;     INT 16h call on the poll path, nothing to optimize. Main's poll
;     takes waiting keys first, idles in INT 28h, polls the mouse every
;     8th idle pass. The ESC-abort paths leave the key in the ring for
;     Main to route (correct). The fix 171 AT gate (INT 15h C0h, model
;     byte >= 0FDh = PC/XT/PCjr skip) is correct.
;   - FIX 1 (restore the ORIGINAL rate, not the factory one): Init now
;     reads the user's current delay/rate with INT 16h AH=03h AL=06h
;     BEFORE the 30 cps speed-up and saves it in svTyp; Done restores
;     THAT pair (fix 171's unconditional 010Ch factory default is
;     gone). The get is pre-loaded with the factory pair: a 1984 AT
;     BIOS dispatches ANY AH=03h as "set", so the call's side effect
;     programs exactly the default (not garbage) and the values come
;     back as the fallback pair; a sanity check (BH<=3, BL<=31) turns
;     any other junk into the default too. On real get-supporting
;     BIOSes the user's own pair is saved and restored.
;   - FIX 2 (\^C can no longer skip the restores): Init saves the \^C
;     flag (INT 21h AH=33h AL=00h) and turns checking OFF (AL=01h
;     DL=0). With it on, a Ctrl+C/Break during a long End/Goto walk
;     raised INT 23h and DOS killed the process - screen, cursor and
;     typematic rate left as the viewer had them. Done sets the flag
;     back unconditionally and clears the 0040:0071 Break latch,
;     which nothing cleared while checking was off.
;   - FIX 3 (clean exit into the shell): Done flushes the BIOS ring
;     (head = tail = 001Eh) - keys queued during a walk (typematic
;     Up/PgDn bursts) would otherwise be typed into the shell after
;     4VIEW exits.
;     it) + svBreak db + svSpare db (pad keeps the word vars even).
;   - VALIDATION: scripts/test_kbd_uni.py drives both real binaries
;     through 4 scenarios x 2 builds and asserts the call sequence and
;     end state: AT + user pair (2,0) -> saved and restored; AT +
;     factory default; AT + hostile 1984-BIOS (get mangles the rate ->
;     ends on the factory pair, not junk); XT (INT 15h C0h fails ->
;     typematic untouched, \^C still handled). Ring flush and Break
;     latch verified after exit. 8/8.
;   - Sizes: -0 15.812, -3 14.520.
;
; 3.37 FULL PROJECT REVIEW + PERFORMANCE ROUND:
;   - AUDIT: every proc re-read end to end this pass (RdLine, CountFull,
;     SeekSoft/FillBuf/GetByte, ScrUp/ScrDn, DrwUp1/DrwDn1, GoLine,
;     WalkMax, DoSearch/MatchStr, DrwCnt/WrCntRow/DrwBar/DrwSt, the
;     pop-ups, Main's whole key switch, MousePoll, HexDraw, AtoU32/
;     U2A32, bookmarks, DetectBinary, PrintFile). No new defects: the
;     3.36 CFEND fix holds, every register contract holds (the vTag
;     writes still precede every VPSTORE, no call site reads CachePos's
;     8086 DX residual, EAX is dead at every dword-clobbering macro).
;   - VALIDATION: a second emulator harness (scripts/test_keys_uni.py)
;     drives BOTH real binaries through a 28-key sequence - Goto
;     dialog, End, Home, PgDn x3, Up x2, search dialog + F3 x2, hex
;     mode + PgDn, wrap toggles, h-scroll - snapshotting curLine/
;     curPos/totLines/eofSeen/vcValid AND the full B800 text buffer
;     after every key. All snapshots identical between the builds
;     (only the title row differs: "4VIEW" vs "4VIEW386", by design).
;     The existing End battery (5 file shapes) still passes.
;   - PERF (-3 only; the -0 build stays byte-identical in code):
;     * RdLine @@dones: curPos = bBase+bIdx as ONE 32-bit add - 3
;       memory ops vs the pair's 6, ~8 cycles per line on EVERY read
;       (walks, paints, counts pay it per line).
;     * SeekSoft's in-block test as ONE 32-bit compare: 2 loads vs 4,
;       the test/jnz pair and its 64 KiB check folded into the jae
;       (bLen <= 12288, so any larger difference is beyond the block).
;       Every paint/scroll re-anchor pays it.
;     * FillBuf's rdHi high-water as ONE dword compare (per refill).
;     * GoLine/WalkMax: the walk counters ride EDI (absolute line) and
;       ESI (remaining) - their high halves survive every callee (all
;       16-bit ops, the uses pushes leave them alone) - so the pair
;       adds become one INC/DEC, WalkMax's limit test ONE cmp, and the
;       per-line note is FUSED: one curPos load feeds the ring AND the
;       vPos note, the CachePos call/ret round trip is gone, the tag
;       pair is one dword store. DI:BP is rebuilt at every exit the
;       callers read (the ESC-abort path included - the walk would
;       otherwise SET32 totLines from a garbage BP; caught on the
;       first assemble review, before any binary ran). ~25 cycles per
;       walked line: Goto and scrollbar jumps are ~12-15% faster on a
;       386, End's known-tail walk likewise.
;   - Sizes: -0 15.732 (unchanged), -3 14.440.
;
; 3.36 REGRESSION FIX (the 3.35 End bug, -3 build only):
;   - REPORT: "Si hago End, salta a una linea mas alla del final. La
;     8086 lo hace bien." The 3.35 CFEND 386 branch broke BOTH halves of
;     the macro's contract:
;     (1) it clobbered BX (mov bx,cHead) while CountFull's scan loops
;         hold BX = the block's END live across every CFEND - the 8086
;         branch saves/restores it with push/pop for exactly that
;         reason. With BX destroyed, "cmp si,bx / jae" (the CR block-
;         edge test) compared SI against slot(line)*4 (0..252), fired
;         spuriously for almost every CR, armed cfCR mid-block and the
;         phantom-line paths added one line per block (plus @@ceof's
;         pending-CR count) - totLines came out inflated and End landed
;         past the last line. The ring entries were also wrong (see 2),
;         so the landing's cache read picked a bogus start.
;     (2) it dropped the "- offset bBuf" of the next-line-start compute
;         (SI is block-RELATIVE), displacing every ring entry the count
;         pass wrote by bBuf bytes.
;     The fix keeps the push/pop BX pair around the 386 body too (DX
;     needs no save: the 32-bit math never leaves EAX) and restores the
;     subtraction as "sub eax,offset bBuf" before "add eax,dword ptr
;     bBase". Verified functionally: both builds emulated end-to-end
;     (Unicorn x86-16, real binary, INT 21h/10h stubs, End key injected
;     through the BIOS ring) agree with the Python reference on
;     totLines/curLine/curPos/eofSeen for 22/23/499+partial/500/5000
;     line files. -3: 14.324 -> 14.388 bytes; -0 is untouched (the fix
;     lives inside the CFEND's if USE386).
;   - Same-pass audit of the other five 3.35 386 branches: VPSTORE/
;     SAVEPOS/RESTPOS/CachePos/RdLine's unget DEC touch only EAX plus
;     their operands, and no call site holds a live EAX across them
;     (the vTag writes precede every VPSTORE by contract) - all clean.
;     CachePos's 8086 branch leaves DX = high(curPos) as a side effect;
;     all five call sites verified to not read it.
;
; 3.35 386 ROUND (thirteenth pass; the 16-bit-pair leftovers on -3):
;   - AUDIT: every hot loop re-read for remaining 16-bit pair sequences
;     in the -3 build. RdLine's store/consume scanners, CountFull's
;     dword scan, WalkMax (it rides RdLine+CachePos), WrCntRow's pair
;     painters, U2A32, MOD32/MAPROW/HEXROWS/BLKCP/BLKFIL and the
;     DrwUp1/DrwDn1 MOVSD slides were already native; five spots were
;     not - all of them per-LINE costs in the walks (GoLine, WalkMax,
;     DoSearch, CountFull) or per-row costs in the cold fills:
;   - VPSTORE (14 sites): the two AX loads / two word stores of curPos
;     into vPos[reg] become one EAX load / one dword store on -3.
;   - SAVEPOS/RESTPOS (10 sites): the four word moves through AX become
;     one dword move through EAX on -3 (ScrUp, DrwUp1 x2, DrwDn1,
;     DrwCnt, PrintFile, DoSearch x4).
;   - CachePos: GET32 curPos + two word stores -> one EAX dword copy
;     (runs once per line in every walk).
;   - CFEND (CountFull's per-line-end macro): the 386 branch drops the
;     push/pop BX/DX pair, computes the next line's start as ONE 32-bit
;     add (movzx eax,si + add eax,bBase - SI's high half is garbage in
;     a 16-bit segment, movzx reads SI only) and writes cache[]/vPos[]
;     as dword stores. add di,1/adc bp,0 kept (INC would not produce
;     the carry the ADC needs). ~14 cycles per line end.
;   - RdLine's exit tail: the unget adjust (fix 225) is one
;     "dec dword ptr curPos" on -3; the 8086 branch keeps the sub/sbb
;     pair. The shared "test dx,dx" exit-reason test that follows is
;     untouched - a first edit lost it and the binary diff (a jnz
;     reading the sbb's flags) caught it before shipping.
;   - The -0 build is BYTE-IDENTICAL to 3.34 (verified by disassembly
;     diff: only @Time differs); all six changes live in if USE386
;     branches. -3: 14.598 -> 14.324 bytes (-274).
;
; 3.34 CLEANUP ROUND (twelfth pass; painters, pop-ups and helpers):
;   - The twelfth pass re-read every painter (Draw, DrwHdr/DrwClr/
;     DrwFrm, DrwCnt, DrwBar, DrwSt, PaintStat, WrCntRow, ScrUp,
;     DrwUp1, DrwDn1, RingPaint, HexDraw), the pop-up family (PopUp,
;     PopLine, PopAsk, AskPaint, SaveBox/RestBox/BoxTop/BoxBot/
;     AdvRow), Init/LoadFirst/StatLoad, PrintFile, ShowInfo,
;     DetectBinary, SetBm/GotoBm, MatchStr, U2A/U2A2/U2A32, Cpy/CpyN,
;     HexB and the whole data zone (every dword/word/byte checked
;     read-write live; the barNum/barDen scratches, rdHi, cfPos/
;     cfLines, pop* state, ask* state all in active use). No further
;     defects found.
;   - CLEANUP (4 sites): "mov ax,vSeg / mov es,ax" and the Init
;     svScr-save's "mov ax,vSeg / mov ds,ax" replaced by the direct
;     "mov es,vSeg" / "mov ds,vSeg" - AX is dead after those loads
;     (BoxTop/PopLine/BLKCP/AdvRow never read it), one byte less per
;     site, and the idiom the 12 other video loads already use. The
;     DrwUp1/DrwDn1 slide setups keep the AX form (they load BOTH ES
;     and DS with it), and SaveBox keeps its CX loads (AX carries
;     rowLen-4 across the loop).
;   - Dead-code scanners still report nothing beyond the three
;     intentional data symbols (ZPAD/BSSPAD, FILEEND stamp) and the
;     BMEMTOP documentation marker.
;
; 3.33 FIX ROUND (eleventh pass; full audit of the reader engine):
;   - The eleventh pass re-read the hot machinery end to end: RdLine
;     (fast/consume/slow scanners, refill, unget, wrap), FillBuf /
;     GetByte / SeekSoft, WalkMax, CountFull (both SWAR and pair
;     scanners, the CR-block-edge and abort frontier), GoLine,
;     CachePos, HexDraw, DrwUp1, ScrDn, MousePoll, Main's whole key
;     dispatch (Up/Down/PgUp/PgDn/Home/End, Goto, bookmarks, wrap,
;     hex, the search ASKSEARCH family) and DoSearch/MatchStr. No
;     further defects found - every contract checked clean.
;   - OPTIMIZED (ShowProg): the scanning and idle branches each
;     copied barDen <- fileSize; the copies were identical, so the
;     store is hoisted out of the branch (one 4-byte copy less per
;     call - ShowProg runs on EVERY FillBuf, ~24 calls on a 768 KB
;     End walk) and the now-unreferenced @@calc marker is gone.
;   - Dead-code scanners still report nothing beyond the three
;     intentional data symbols (ZPAD/BSSPAD, FILEEND stamp) and the
;     BMEMTOP documentation marker.
;
; 3.32 FIX ROUND (tenth pass; inc/inc -> add 2 on the 386, one real
; bug it exposed, full re-audit):
;   - FIXED (WrCntRow's pair loop, 386 build only - the missing 77th
;     column): the loop tail's "jnc @@feven" is supposed to read the
;     ODD-WIDTH carry of "shr cx,1" (visCols odd -> paint the last,
;     unpaired column). But the 386 body advanced DI with ADD2 di
;     ("add di,2") INSIDE the loop, and ADD2's 386 expansion is a
;     flags-clobbering ADD - the jnc read the LAST add's carry (0
;     for any even DI, i.e. almost always) and skipped the odd tail
;     char: every FULL row painted 76 of 77 columns on the 80-column
;     screen, leaving the 77th as the pad's space. The 8086 build was
;     never wrong (its LOOP does not touch CF). Fixed with the 3.29
;     PopAsk idiom: one flagless "lea di,[di+4]" advances DI past
;     both stores ("mov es:[di],ax" + "mov es:[di+2],ax"), the jnc is
;     shr's own parity again, and the loop is 2 bytes shorter (the
;     PADN alignment pad above recomputes by itself).
;   - OPTIMIZED (the requested inc/inc -> add 2 sweep, 386 build):
;     the only literal inc/inc pair the -3 build still emitted was
;     PopAsk's cursor park (inc dh / inc dh -> ADD2 dh: 1 byte
;     shorter on the 386, the same 4 clocks on an 8088; flags are
;     dead - the next mov re-arms them). The two hand-rolled
;     "if USE386 add ax,2 / else inc ax inc ax" sites (ShowProg's
;     gauge row, DrwDn1's bottom row) are now plain "ADD2 ax" calls -
;     the macro emits the identical bytes; one source form less.
;     (The remaining inc/inc texts in the source are ADD2's own 8086
;     expansion and the 8086-only branches - correct as they are.)
;   - The tenth pass audited the bodies not re-read this round
;     (FillStdin, RingPaint, WrTxt, DrwHdr, DrwClr, DrwCnt's fill and
;     tail, PopUp, PopLine, PopAsk, AskPaint, AskSrch, U2A, U2A2,
;     MatchStr, PrintFile's tails, ScrUp's slow tail, Init's LFN
;     probe/open, DrwBar's thumb math): no further defects found.
;     The dead-code scanners still report nothing beyond the three
;     intentional data symbols (ZPAD/BSSPAD alignment pads, FILEEND
;     stamp) and the BMEMTOP documentation marker.
;
; 3.31 FIX ROUND (ninth pass; full audit - dead code + the GoLine
; contract):
;   - FIXED (GoLine's walk count): the proc's own contract (fix 250)
;     is "the walk count is the 32-bit CX:SI pair" - and four of its
;     nine callers (ScrDn's @@sdng, Main's PgDn, ScrUp's @@upgo,
;     DrwDn1's @@dn1g, SetBm) load exactly that pair before the call.
;     But the BODY reloaded it from curLine (GET32 curLine,cx,si),
;     silently ignoring the caller's pair. For eight callers curLine
;     IS the count, so nothing showed - but ScrDn's @@sdng (the
;     3.20 "both slots stale" heal) passes frontier+1: the walk
;     landed on the TOP instead of the line after the frontier and
;     @@sdni then seeded a FALSE below-line note (vPos = the top's
;     start, vTag = frontier+1, a matching-but-wrong pair). The next
;     Downs validated the false note and re-consumed old lines,
;     inflating the discovered total past what was really read until
;     a DrwDn1 cold fill / the PgDn re-anchor healed it. GoLine now
;     walks the CALLER's CX:SI (the header's contract, byte-for-byte
;     what @@sdng's own comment describes); the four callers that
;     relied on the curLine reload load the pair explicitly (End's
;     two GoLine paths, MousePoll's thumb, GotoBm).
;   - FIXED (DrwDn1's cold fill left the below-line note UNtagged):
;     the 3.19 anchor contract says every painter records the next
;     line's start; DrwDn1's cold path VPSTOREd it without the vTag
;     the 3.20 hot-fetch validation requires, so the first Down after
;     every cold fill fell to the slow @@sdnx consume (linesVis+1
;     re-reads) even though the note was exact. The tag rides now
;     (DrwCnt's fill already wrote it), and the carry into the high
;     word is taken before curLine's low word loses it.
;   - REMOVED (dead code): the HPOSMAX and LINEWID equates. 3.23 made
;     the geometry runtime (visCols/hWinMax are variables now); both
;     equates had zero references left - HPOSMAX's whole story is
;     told at hWinMax's own definition, and WrCntRow's low-byte
;     compares stay documented there and at fix 66.
;   - FIXED (stale comment, zero code change): ShowProg's 3.24 gauge
;     block still promised the VIEW gauge (curLine/totLines) for the
;     idle state, but 3.27 redefined the idle gauge as the LOADED
;     progress (rdHi - it never regresses when the view seeks
;     backward). The bullet now matches the code and points at
;     rdHi's own comment; the code was already 3.27-correct.
;   - The ninth pass re-audited the remaining unreviewed bodies
;     (ParseCmd, Init, FullPath, SeekSoft, LoadFirst, FillStdin,
;     RingPaint, Main's full switch, MousePoll, ReadKey, ScrUp/ScrDn,
;     DrwUp1/DrwDn1, WrCntRow, CachePos, GoLine, WalkMax, CountFull,
;     FillBuf, GetByte, RdLine, Draw/DrwHdr/DrwClr/DrwFrm/DrwBar,
;     PaintStat, Done, ShowHelp, Cpy, U2A/U2A2/U2A32, AskSrch,
;     AtoU32, ShowInfo, PrintFile, DoSearch, MatchStr, DetectBinary,
;     HexDraw/HexB and the whole data/BSS chain): no further defects
;     found. A lexical dead-code scan (labels, procs, macros, data
;     symbols, unreachable instructions, write-only variables) comes
;     up empty beyond the two equates above.
;
; 3.30 FIX ROUND (eighth pass; full review - the popup save was STILL
; broken, plus End's landing tags):
;   - FIXED (THE "queda basura cuando se cierra un popup" report, ROOT
;     CAUSE - every screen size, every popup, both builds): SaveBox
;     preloads the per-row stride in AX (rowLen-4) BEFORE switching DS
;     to video (3.28's rule - correct idea), but its own segment loads
;     ran THROUGH AX: `mov ax,vSeg / mov ds,ax / mov ax,ss / mov
;     es,ax` destroyed the preload, and `AdvRow si,ax` then advanced
;     the save cursor by SS-2*BP - the PSP SEGMENT VALUE (thousands of
;     bytes per row instead of rowLen-4-2*BP). Row 1 of popSave held
;     the box's real row; rows 2+ held whatever sits at
;     B800:popOff+k*(SS-2*BP) (the other video pages / address holes).
;     RestBox then painted that garbage over the background when the
;     popup closed - F1/F10/I/errors (PopUp) and every find/goto
;     prompt (PopAsk) left trash on screen. The segment loads go
;     through CX now (scratch: the loop's first LEA reloads it); AX
;     survives the whole loop holding rowLen-4.
;   - FIXED (End with a KNOWN total, "el visor salta a lineas del
;     final" class): the known-total branch's tail walk numbers lines
;     from the SEEK POINT (fileSize-BACKSCAN), but the landing block
;     tagged vPos/vTag with DI:BP-linesVis - a small FALSE line
;     number whose ring slot held an EOF-region byte offset. Visiting
;     that line later (Up from curLine = DI:BP-linesVis+1, a Goto...)
;     validated the false tag and SeekSoft'd the reader to the END of
;     the file. The tags now come from curLine (totLines-linesVis, the
;     true absolute landing set at @@doend). An ESC-aborted tail walk
;     also poisoned the cache read (its ring stops at the abort
;     frontier): it routes to GoLine now.
;   - FIXED (End, KNOWN total, huge-line files): when BACKSCAN covers
;     < linesVis+1 lines the old fallback read the walk's FIRST entry
;     (line totLines-DI:BP) - a page BELOW the true landing while
;     curLine said totLines-linesVis: the status and the view lied to
;     each other. The KNOWN branch now walks exactly with GoLine
;     whenever the ring cannot serve the whole view (shallow, aborted,
;     or landing row 0); the UNKNOWN branch keeps its cache reads
;     (its walk IS absolutely numbered).
;   - FIXED (version leftovers of the 3.29 round): VMIN stayed 28, so
;     the title bar, the F1 help and the About box printed "3.28" in
;     the 3.29 build (the stamp said 4VIEW329). VMIN is 30 and the
;     stamp <4VIEW330> now; all three strings ride VMIN.
;
; 3.29 FIX ROUND (seventh pass; 8086 codegen + the last popup leftover):
;   - FIXED ("queda basura cuando se cierra un popup" on >80-column
;     modes): AskPaint built the input row's address with the FIXED
;     160-byte stride (shl 5 + shl 2 + add), a leftover of the
;     pre-3.23 fixed 80-column layout every other painter had already
;     dropped. PopAsk lays the box out with the real rowLen
;     (PopCorner), so on any 81..132-column screen the prompt text
;     was painted at a DIFFERENT address than the box: outside the
;     popSave rectangle RestBox restores, and every keystroke left
;     ATTR_POP cells behind that closing the prompt never put back -
;     the trash on screen after the popup. The address multiplies
;     rowLen now.
;   - 8086 CODEGEN (smartpp rule P497, "sub R,2 -> dec/dec", applied
;     in the source; the 386 build keeps the single SUB via the SUB2
;     macro, so both builds stay byte-stable): DrwUp1's two scroll
;     strides (sub si,2 / sub di,2), DrwFrm's right-border offset
;     (sub bx,2) and PopUp's/PopAsk's border-pair centering
;     (sub ax,2 twice). All five sites use a 16-bit register with
;     dead flags: 2 bytes against 3 and no immediate fetch on the
;     prefetch-bound 8088 bus. The 8-bit "sub al,2" in Init stays:
;     "sub al,imm8" is 2 bytes, two "dec al" are 4.
; 3.22 FIX ROUND (sixth pass; the REAL exit-screen root cause):
;   - FIXED (18, CRITICAL - "al salir el buffer de pantalla se restaura
;     mal, como si se hubiera corrompido"): Init's screen save computed
;     the page size AFTER "mov ds,vSeg" - "mov al,scrRows" fetched
;     DS:[scrRows] with DS=B800 (VIDEO RAM), so the copy length came
;     from the video content, not the variable. The clean emulator's
;     zeroed page made the count 0: "rep movsw" copied NOTHING and svScr
;     kept the RAM DOS leaves behind the image (masked by the zeroed
;     test video AND zeroed test RAM - the restore wrote zeros identical
;     to the pristine page, so every byte-exact check passed for three
;     rounds). Real DOS returns leftover video junk: a SHORT save (the
;     tail of svScr never filled) or a junk-sized sweep. Done then
;     restored that unsaved memory over the shell screen at exit.
;     Fix: scrRows*160 computed BEFORE the DS switch; the product parks
;     in CX for BLKCP. Verified at binary level (the scrRows load now
;     precedes mov ds,vSeg in both builds) and with dirty-RAM + dirty-
;     svScr sessions: exit restore is byte-exact again.
;   - FIXED (19, same class - "Up y Down dibujan mal" in real DOS):
;     DrwUp1/DrwDn1 read "mov ax,linesVis" AFTER "mov ds,vSeg" - the
;     slide count also came from video RAM. The emulator's zero made
;     the count 0FFFFh (huge: the slide still covered the visible rows,
;     so the tests passed); real DOS junk made it ARBITRARY - a partial
;     slide, rows left unslid. Fix: (linesVis-1)*160 computed before the
;     DS switch, parked in BX for the SI/DI/count setup.
;   - AUDIT (class closed): all 8 "mov ds,ax" sites reviewed; KeyAvail/
;     ReadKey/End-flush (DS=0/0040h, the BIOS ring) are intentional;
;     SaveBox touches no data variables under DS=video; the es:[...]-
;     absolute accesses are the BDA/video mode byte only.
;
; 3.21 FIX ROUND (fifth pass; prompt UX + exit-screen integrity):
;   - FIXED (prompt caret): the Find/Scan/Back-find/Goto prompts ran
;     with the cursor still hidden (Init sets CX=2000h before the
;     load and nothing showed it again). PopAsk shows a visible
;     cursor (AH=01, shape 0607h) once the box is up, AskPaint parks
;     it at the end of the typed text (AH=02: row popRow+2, col
;     popCol+1+askCnt) on every keystroke and backspace, and the
;     prompt hides it again before restoring the screen behind the
;     box. Done still restores the user's own shape/position.
;   - FIXED (exit-screen integrity): see FIX B below.
; 3.20 FIX ROUND (fourth pass; probe-driven, function-by-function):
;   - FIXED (CRITICAL - Up/PgUp after End/Goto showed file-top lines
;     with the right status line): the 3.19 vPos notes indexed the
;     ring with BP, the HIGH word of the DI:BP counter ("(DI:BP) mod
;     64 = BP mod 64" is inverted - 65536 = 1024*64, the remainder
;     is the LOW word's). Below 64K lines BP = 0: every note landed
;     in slot 0, slots 1..63 kept their boot values, and ScrUp's
;     vPos[curLine-1] fetch read line 0's start. The five note sites
;     (CFEND, CountFull @@cf0, WalkMax, GoLine, DoSearch) index DI.
;   - NEW: vTag - every vPos entry carries the exact 32-bit line its
;     start belongs to; every read validates it (ScrUp hot, ScrDn's
;     frontier anchor, the PgDn re-anchor, DrwDn1's hot bottom, the
;     DrwCnt/DoSearch top anchors). The 64-entry ring is aliased by
;     any note 64 lines apart - the End/Goto walks note EVERY line,
;     so deep scrolling after End/Goto could read a foreign line's
;     start (the "Up y Down dibujan mal" class). A failed check
;     falls back to an exact path: ScrUp to its rescan (re-anchored
;     on the validated top or a GoLine walk), ScrDn to a top-anchored
;     consume (or a GoLine walk with an EOF honesty check), PgDn/
;     DrwDn1/DoSearch to GoLine. Init zeroes vTag so an unnoted slot
;     reads stale, never a false match of leftover RAM.
;   - FIXED (latent): DrwDn1's cold fill parsed the view from curPos,
;     which 3.19's ScrDn leaves on the line BELOW the view - the fill
;     would paint one page low. It re-anchors on the validated top
;     first. DrwUp1's cold path is safe (ScrUp leaves curPos on the
;     new top). Version stamp <4VIEW320>.
; 3.19 FIX ROUND (third bug-report pass; full function review):
;   - FIXED (search prompt): SaveBox pushed park/ES/DS but popped
;     DS/park - "pop park" restored the pushed ES value (B800), so
;     PopAsk painted the prompt row from DS:B800 (NUL): an empty box
;     with no "Find:" text. Park is pushed LAST / popped FIRST now;
;     ES stays pushed for the caller's single "pop es".
;   - FIXED (Up): ScrUp's hot path popped cache[cHead-1] as "the line
;     above the top" - true only in the pre-3.00 pre-counted design.
;     ScrDn's CachePos records the FRONTIER, walks record every line
;     to EOF: the pop landed linesVis lines off (Down+Up painted the
;     discovered line at row 1; End+Up duplicated the last line). The
;     new top's start now comes from vPos[curLine mod VPOSN].
;   - FIXED (Down/PgDn): ScrDn consumed "the line at curPos" and
;     called it the frontier - false after an Up or a search landing
;     (the reader sits on the top there): totLines inflated and the
;     reader crawled a page behind. The PgDn key then repainted the
;     FULL view from curPos (the frontier): the view showed a page
;     BELOW the status line and poisoned vPos/slots for later Downs.
;     ScrDn anchors at vPos[(curLine+linesVis) mod VPOSN] (the true
;     frontier, noted by every painter) and consumes exactly that
;     line; Main's PgDn case re-anchors curPos on the new top before
;     the repaint.
;   - FIXED (Up after End/Goto/search): vPos only had the painted
;     rows - the walkers/scans parsed lines without noting starts,
;     so the first Up's vPos[curLine-1] fetch could read a slot
;     aliased 64 lines back. WalkMax (BOF starts), CountFull (entry
;     + CFEND), GoLine and DoSearch's scan now note vPos[line mod
;     64] with the absolute number; the known-total End notes its
;     landing top and the line above from the ring it just read.
; 3.18 FIX ROUND (second bug-report pass):
;   - FIXED (status %): the bottom->100% rule fired while the total
;     was still the discovered-so-far frontier - in STDIN mode the
;     view bottom ALWAYS touches the frontier, so the gauge read 100%
;     for the whole pipe load. The rule now runs only with the total
;     final (eofSeen); while a pipe loads the gauge is the plain
;     curLine*100/totLines fraction again, and 100% appears at the
;     bottom once the pipe drained (the original bug-5 report).
;   - FIXED (status %, 8086 build): the percent divided by
;     curLine+linesVis instead of the total (the 3.17 bottom test
;     clobbered the divisor pair) - inflated mid-file percents.
;     Hex mode's percent now divides by hexRows again (the divisor
;     is the DX:AX the caller passes; it had drifted to totLines).
;   - FIXED (view cache, hot Down): DrwDn1's hot path parsed the new
;     bottom line into the OLD TOP's FIFO slot, but the 3.17 ring is
;     the compile-time LINES_VIS (48) slots with a "line mod 48"
;     discipline - at 80x25 (linesVis 23) the two disagreed and every
;     hot Down moved the cache one slot off the canonical map: the
;     view repaint read one page off (shifted rows / blank rows) and
;     drifted further with each scroll. The hot parse now targets
;     (curLine+linesVis-1) mod ringN and vSlot keeps its DrwUp1
;     contract (the top's slot).
;   - FIXED (status %, pipes): EOF on a pipe never set eofSeen - the
;     file branch does at @@seof, so a DRAINED pipe kept a partial
;     percent at the bottom forever (the original bug-5 report was a
;     pipe: "Line 95/117 80%"). ScrDn's STDIN branch marks it now;
;     totLines is exact there by construction.
;   - FIXED (search): the forward scan trusted "the reader sits on
;     the start of curLine" - false since the 3.00 lazy-load (after
;     LoadFirst and after every Down the reader is ONE PAGE BELOW
;     the view top). The scan started a full page below the view,
;     missed matches on screen ("Text not found" for text in the
;     window) and numbered the hit a page low: the status then
;     disagreed with the view and Up/Down/PgDn rebuilt from the
;     wrong base (the "window content disappears" report). The scan
;     re-anchors at vPos[curLine mod VPOSN] - the top line's start,
;     stored by every painter. Hex mode keeps the old anchor.
; 3.17 FIX ROUND (bug-report pass):
;   - FIXED (6/7, long files): the buffer chain outgrew the 64 KiB COM
;     segment when the 50-row support landed (BUFSZ 32 KiB + RSLOTS 96
;     slots + svScr 9600 ... > 64K), so vCache slots >= 25 wrapped onto
;     the code and vPos/tBuf/hxBuf aliased into bBuf: the viewer lost
;     track of its position on long files ("Line 94/?", PgDn-to-end
;     blanking). BUFSZ is 16 KiB and RSLOTS 64 now; the file-mode ring
;     is the compile-time LINES_VIS (48) so every slot-wrap constant
;     matches the ring discipline (line mod 48).
;   - FIXED (8, 4view386 on QEMU): the CPU guard read "bits 12-15 stuck
;     set" as a pre-386 CPU, but that is ALSO the PUSHF signature of a
;     real 386+ under a V86 monitor (EMM386/JEMM386). A 286-style shift
;     probe now separates a real 8086/186 from a 386 in V86 mode, and
;     the second probe tests IOPL+NT (7000h) so a 286 is refused again.
;   - FIXED (3, help window): the key/description columns of the help
;     text did not line up and F3/F9 were undocumented; helpTab is
;     realigned and spells them out.
;   - (1) search prompt: SaveBox parks PopAsk's SI before the video
;     cursor load (already in this source - verified on the battery).
; 3.16: ONE REAL BUG FIXED + 386 BUILD SPEED-UPS + STATE-BLOCK SIZE TRIM.
;   - FIXED: the Info popup (I) showed the file's TIME where the DATE
;     belongs and the DATE where the TIME belongs. INT 21h AX=5700h
;     returns CX=time and DX=date; ShowInfo parked CX in BX for the
;     day/month/year extraction (date fields of DX) and parked DX for
;     the hour/minute extraction (time fields of CX), so the date line
;     printed bits of the time and the time line printed bits of the
;     date (e.g. an 11:34:02 stamp displayed as "1-2-2026"). The parks
;     are swapped: BX=DX for day/month/year, BX=CX for hour/minute.
;     The extractions themselves were already correct.
;   - FASTER (386 build): U2A32 now keeps the 32-bit value in EAX and
;     divides once per digit with DIV r32, instead of the two-DIV r16
;     pair dance - called 2-3 times per status repaint. The 8086 path
;     is unchanged. Output is identical for every 32-bit value.
;   - FASTER (386 build): MAPROW (the scrollbar-click mapping) takes
;     the native MUL r32 + DIV r32 when USE386 - the same exact
;     quotient the three-word 8086 product computes, ~10 instructions
;     less per click and 16 bytes less code. The 8086 path is
;     unchanged (it stays EXACT - verified against mul/div semantics).
;   - SMALLER (both builds): srSave, prnSave, prnH, askMax, askBuf and
;     askCnt move from the initialized data tail into the Init-cleared
;     state block (fix 97's write-before-read audit covers all six:
;     PopAsk/DoSearch/PrintFile write them before any read) - the COM
;     stops carrying 16 bytes of run-time scratch. The dword/word
;     grouping is preserved, so wDest/vSeg keep their even alignment.
;   - SMALLER (both builds): PrintFile's proc uses drops SI/DI/ES -
;     the body never reads or writes them (its only ES user is PopUp,
;     which balances its own save/restore). Contract unchanged.
;   - NO dead code found: a full-source symbol scan (labels, procs,
;     data, equates, references) comes up empty beyond the four
;     required image anchors (ZPAD/BSSPAD pads, FILEEND stamp,
;     BMEMTOP marker). Consistent with 3.13-3.15's sweeps.
;   - Version stamp <4VIEW316>. Assemble with -0 and -3 and run the
;     usual battery before shipping.
;
; 3.15: COMPATIBILITY + FINAL DEAD-CODE SWEEP + MICRO-CLEANUPS.
;   - FIXED: JFAST/JNATIVE required SMART.INC >= 4.03. The shipped
;     smart.inc is v4.02 (__SMART_INC__=402), so the old condition
;     never activated and a forced JNATIVE would have been an undefined
;     symbol. Now: when >= 403 call JNATIVE; on 4.02 and earlier the
;     SMART trampolines stay (correct, never "too far"). Clear comment.
;   - CONFIRMED dead (already gone from live code, only historical notes
;     remain): tailEnd, progSize, walkMode, liveLast, estDone,
;     svDate/svTime, srSave2, wrapTop, @@cfres, the dead INC SI in
;     ParseCmd. No further live references found by full-source scan.
;   - MICRO: version stamp and FILEEND updated to <4VIEW315>; header
;     notes the 4.02-compatible JFAST path. No behavioural change.
;   - Version stamp <4VIEW315>. Assemble with -0 and -3 and run the
;     usual battery before shipping.
;
; 3.14: REVIEW PASS - REAL BUGS FIXED, DEAD STATE REMOVED, SMALL SPEED-UPS.
;   - FIXED: the AT typematic speed-up never ran. Init called INT 15h with
;     AX=0C00h (AH=0Ch, an unknown function) instead of AH=0C0h (get system
;     configuration), so the call always failed and svType stayed 0. It also
;     loaded only BL for INT 16h AX=0305h: that call takes the DELAY in BH
;     and the RATE in BL (BH held garbage), and Done restored with BL=22h
;     (24 cps) instead of the AT default (500 ms / 10 cps). Now: STC before
;     INT 15h/C0h (an IRET stub leaves CF alone), BX=0000h to set 30 cps /
;     250 ms, BX=010Ch to restore.
;   - FIXED: Ctrl+P (print) at the top of the file broke the reader. The raw
;     INT 21h reads of PrintFile moved the DOS file pointer to EOF while
;     bBase/bLen stayed 0; at curPos=0 SeekSoft took its "exactly at the
;     block end" path (no DOS seek), the next refill read at EOF, the viewer
;     believed the file had 23 lines (eofSeen). PrintFile now invalidates
;     bBase (DROPBUF) so SeekSoft re-seeks for real.
;   - FIXED: Right and Ctrl+Right at the right edge returned the low byte of
;     hPos in AL (the "mov ax,hPos" compare), a non-zero "moved" flag: a
;     useless full repaint on every typematic repeat. They compare the
;     memory word now and keep AL=0.
;   - FIXED: Info (I) printed the file time without leading zeros ("12:5"
;     for 12:05, "1-2-2026"). New U2A2 prints day/month/hour/minute as two
;     digits (AAM, one STOSW).
;   - FIXED: Init called INT 33h blindly. On plain DOS without a mouse
;     driver the vector is 0000:0000 (or an IRET stub): the call jumped to
;     0000:0000 and hung. The vector is checked first (AX=3533h).
;   - REMOVED (dead): tailEnd (set to 0 in three places, never to 1 since
;     3.04 replaced the near-end End; the @@seof test was always true),
;     the unused @@cfres label, a dead INC SI in ParseCmd.
;   - DATA LAYOUT: cfPos/cfLines joined the dword group and the post-zEnd
;     words now precede the bytes, so every dword/word stays even-aligned
;     (wDest is read several times per line) without tailEnd's byte.
;   - FASTER: DoSearch polled the keyboard ring once per LINE (a segment
;     load + 3 memory reads per line); now once per 16 lines, like WalkMax.
;   - Version stamp <4VIEW314>.
;
; 3.13: THOROUGH SOURCE CLEANUP + MICRO-OPTS (stable 3.12 base).
;   - Full audit: no remaining dead variables (progSize, walkMode, liveLast,
;     estDone, svDate/svTime, srSave2, wrapTop etc. already retired in prior
;     revisions). All declared state is live and referenced.
;   - Confirmed CFEND LOCAL-first, CountFull SWAR hasless correct, ScrUp
;     giveup + 8000-cap hang-free, DrwBar/DrwSt 32-bit divisor push order,
;     DoSearch O(distance), MatchStr first-char, WalkMax ESC every 16.
;   - NEW: ShowProg 386 path uses native 32-bit MUL/DIV (avoids NRM32
;     variable-shift loop; exact for any file size, fewer cycles when the
;     high word of size is nonzero). 8086 path unchanged.
;   - Micro-opts retained / verified for both 8086 (pair/FastMul/NRM32) and
;     386 (native dword SWAR, MUL/DIV r32, DEC/JNZ, PADN alignment).
;   - Version stamp <4VIEW313>. SMART.INC 4.03 JFAST retained.
;   - No behavioral change. Ready for -0/-3 battery before production.
;
; 3.12: HANG FIX + micro-opts
;   - FIXED: ScrUp infinite loop (giveup after one BOF attempt + 8000-line cap).
;   - FIXED: CountFull liveLast removed (status freeze past 64K lines).
;   - FIXED: End flushes BIOS keyboard ring (typematic re-entered CountFull).
;   - Home: resets ring/cache state then SeekSoft (@@hard when bBase near EOF).
;   - OPT: WalkMax ESC poll every 16 lines (test di,0Fh).
;;   - CFEND: LOCAL is first statement (ASMC A2012).
;   - NOT kept: CachePos/CFEND branchless inc (SBB polarity oscillated).
; 3.10: POST-REVIEW - source-level verification of 3.09 fixes. Critical paths
;       (RdLine SWAR/pair, CountFull, MatchStr first-char, O(distance) DoSearch)
;       confirmed optimal. SMART.INC 4.03 JFAST retained. Micro-cleanups:
;       PopAsk "mov ax,8 / mov popRow,ax" -> "mov popRow,8" (direct imm).
; 3.09: REVIEW PASS - TWO REAL BUGS FIXED, SEARCH MADE O(DISTANCE), 8086 JUMPS.
;   - FIXED (386 build): the scrollbar thumb and the percentage were wrong.
;     DrwBar/DrwSt built the 32-bit divisor with "push ax / push dx / pop ebx":
;     the LAST push is the LOW word on x86, so EBX was AX:DX (travel<<16 for
;     any file under 64K lines) and the quotient came out 0: thumb pinned to
;     the top, "0%" forever. Now "push dx / push ax" (3 sites). The 8086 build
;     never used the stack form and was right.
;   - FIXED: WalkMax never returned CF=1. @@done set it with STC and jumped to
;     @@grow, whose tail is a CLC: Goto fell into the "EOF/ESC" branch and put
;     the target line JUST BELOW the view (view = target-23..target-1). The
;     tail is "cmp escHit,1" now: CF=1 exactly when the limit was reached.
;   - FIXED: a cancelled search prompt (ESC) or a Goto destroyed the pattern.
;     PopAsk wrote NUL at srPat[0] on ESC and G typed its digits INTO srPat;
;     the next F3 searched garbage. The prompts type into askTmp/gtBuf now and
;     only a non-empty search pattern is copied (AskSrch, which also replaces
;     the 7-fold ASKSEARCH body and pre-folds a caseless pattern). PopAsk drops
;     extended keys (F-keys arrive as AL=0 and were stored as NUL pattern
;     characters). Goto accepts 10 digits (it stopped at 99999 lines).
;   - FASTER: DoSearch walked the file from BOF before every forward scan AND
;     again (GoLine) to land on the hit. It scans from the current line now and
;     lands on the start noted before the hit line was read: O(distance).
;     MatchStr: first-character scan + verify over a pre-folded pattern.
;   - FASTER (8086): JFAST (see below). SMALLER: DrwSt shares one percent block.
;   - SMART.INC 4.03 (JNATIVE/JEXTEND). NOT re-assembled: no ASMC here -
;     verified by reading only; assemble and run the battery before shipping.
; (c) 2025-2026 Javier Gutierrez Chamorro (Guti)
; 3.04: END'S UNKNOWN-TOTAL PASS IS CountFull - A FLAT BLOCK SCAN.
;       Counting lines does not justify paying the line engine: the old
;       WalkMax pass paid, PER LINE, RdLine's call with its 7-register
;       save/restore, the CachePos call, the curPos update with the
;       unget adjust and the length byte (~200 cycles on top of the
;       scan, all for one number). The unknown-total End now runs
;       CountFull:
;   - Flat scan per block: the same FillBuf (the progress bar stays
;     live, error-as-EOF is inherited), but the line ends are counted
;     straight out of the block: a SWAR dword loop on the 386 (a
;     cheaper cousin of RdLine's filter - 7 instructions and 26 code
;     bytes per dword instead of 11 and 42; on a 30 MB pass the
;     per-dword budget IS the product), a pair loop on the 8086.
;   - A line end costs two INLINE things (the CFEND macro, no calls):
;     a 32-bit increment and the ring write of the next line's start.
;     The ring stays exact: cache[cHead-23] is still the start of line
;     T-23, so End positions the last view with no second pass.
;   - A pending CR crosses the block boundary on a flag (cfCR - no
;     GetByte, no unget); a file that ends in a terminator leaves a
;     ghost entry that is popped, exactly like WalkMax did.
;   - ESC aborts per 32 KiB block (a few ms) and is CONSUMED; totLines
;     grows to the count and eofSeen stays 0: the same frontier
;     contract as before. A real EOF finalizes totLines/eofSeen - the
;     pass IS the discovery.
;   - Semantics identical to RdLine: CR/LF/CRLF (CRLF counts one),
;     VT/FF are data, the final partial line counts, an empty file is
;     0 lines. Verified by exhaustive simulation: ~450,000 random
;     cases (blocks of 1..12 bytes, with and without an ESC abort)
;     against a reference model of the existing scanner, without one
;     discrepancy. The fuzzing also caught three real bugs of the first
;     draft (a final CR counted as one partial line too many; the
;     abort left one entry too many in the ring, de-centering
;     cache[cHead-23] by one line; and a CRLF's eaten LF shifted the
;     scan schedule one byte, over-running the block end - the eat
;     paths now recompute the dword/pair count from SI, @@dres/@@pres).
;   - What does NOT change: there is still NO pass at load (the first
;     view stays instant); End is still the only moment that pays a
;     full pass, once per file. The KNOWN-total path keeps its
;     original WalkMax (it already walks <= 32 KiB, nothing to gain)
;     and so does wrap (there "lines" are visual rows and only
;     RdLine's LINEWID-capped scanner can count them). Goto too (it
;     stops at a limit; CountFull always reaches EOF).
;   - Review simplifications: KeyAvail returns what it looks at (AX =
;     the key word, BX = the head offset) without consuming the ring;
;     the manual peeks of WalkMax and DoSearch folded into the macro
;     (two push ds/peek/pop ds prologues less) and End's STDIN drain
;     protects its counter with push/pop bx. EatEsc consumes the
;     abort ESC as a BRANCHLESS macro ((head-001Eh+2) AND 01Fh - the
;     ring is 16 words at 0040h:001Eh), shared by both walkers (and
;     by DoSearch's key drain). FillBuf no longer preserves registers:
;     the uses bx/cx/dx was unnecessary (RdLine recomputes SI/BX at
;     @@fx and zeroes DX explicitly; GetByte reloads BX) - six bytes
;     and eight cycles less per block; its dead code fell with it
;     (mov cx,ax / @@rst: mov ax,cx parked a count for a reload that
;     never came). The three spots that DID hold a register across
;     GetByte's refill (DetectBinary's probe and HexDraw's row read
;     counted CX there on fix 222's premise; RdLine's @@slowin tested
;     jcxz) now count with DI against their buffer/slot ends - no
;     push/pop anywhere. DoSearch's dead @@skip label
;     removed; contract comments updated (KeyAvail's cited a retired
;     CountLines).
;   - Version 3.04 (stamp <4VIEW304>). SMART.INC needs no change. No
;     ASMC in this environment: everything is verified at source level
;     (directive balance, labels, push/pop pairs of the edited blocks).
; 3.02c: END always fast (option A). Near-end seek + tail WalkMax in
;       both cases. Known total: exact numbers restored. Unknown:
;       totLines restored, eofSeen=0, status shows "Line N/?", view at
;       the true last lines. tailEnd prevents Down from locking a
;       wrong final total. Up works in the last ~64 lines (ring);
;       Home always rewinds to real BOF. No slow full-file scan on End.
; 3.02b: full-walk-on-unknown attempt (correct but slow first End).
; 3.02: density-estimate attempt (produced 677, broke Up/Home).
; 3.01: A CRITICAL SCROLL FREEZE FIX, TWO BUG FIXES, AND AN END FIX.
;   - SCROLL FROZE AT LINE ~677 (CRITICAL): SeekSoft's @@empty path (curPos
;     exactly at bBase+bLen, the 32 KiB block end) zeroed bLen WITHOUT
;     advancing bBase, breaking the invariant file_ptr == bBase+bLen.
;     The next refill read the right bytes but left bBase stale by 32 KiB,
;     so curPos = bBase+bIdx drifted. @@empty fired again on the next
;     DrwDn1, the second block was SKIPPED, the file pointer raced ahead
;     of curLine and hit EOF prematurely (~line 677 on a big file with
;     ~48-byte lines). ScrDn @@seof set eofSeen=1 and the gate froze
;     cursor/PgDn/End. Fixed: @@empty advances bBase by the old bLen
;     before zeroing it (3 instructions).
;   - END STOPPED AT LINE ~677: FillBuf's walkMode ESC-peek read the BIOS
;     keyboard ring on every 32 KiB refill during WalkMax. The peek
;     interfered with the DOS INT 21h AH=3Fh read at the buffer boundary,
;     causing FillBuf to return 0 (false EOF) at the first 32 KiB block.
;     Fixed: the ESC check is moved from FillBuf to WalkMax's loop (once
;     per LINE, not once per FillBuf). FillBuf no longer touches the
;     keyboard ring at all.
;   - END WAS SLOW (walked the whole file from BOF): 3.01 replaces the
;     WalkMax-from-BOF call with a seek-near-end: seek to fileSize-
;     BACKSCAN (one FillBuf), consume the partial first line, walk only
;     the tail. O(BACKSCAN) instead of O(fileSize) - milliseconds
;     instead of seconds. The old fast path (eofSeen → GoLine) is
;     replaced by a no-op check (already at end? → skip). totLines is
;     approximate (count from the seek point) but the VIEW is exact
;     (the last 23 lines). WalkMax no longer resets curPos (the caller
;     sets it: BOF for Goto, fileSize-BACKSCAN for End).
;   - DrwBar's scrollbar was FULL at load on every file whose scan was
;     not done (eofSeen=0, the common case right after LoadFirst):
;     "mov bl,isFile / jz @@f" tested STALE FLAGS - mov does not set
;     them, so the jz rode the ZF from the preceding "or bl,hexMode"
;     (always ZF=1 when both are 0) and always jumped to the full-thumb
;     path. Fixed: "cmp isFile,0 / jz @@f" sets the flags itself.
;   - DrwSt's line count was WRONG for files with >65535 lines whose
;     totLines had a zero low word: "or ax,dx" clobbered AX (AX=AX|DX),
;     so 0x10000 (65536) displayed as 0x10001 (65537). Fixed: "test
;     ax,ax / test dx,dx" tests without clobbering either word.
; 3.00: FILES OF ANY SIZE - THE FULL-FILE PRE-SCAN IS GONE. Until now
; Init ran CountLines over the WHOLE file before the first key (that is
; why the progress bar snapped 0..100 "de golpe": the scan it measured
; is fast). v3.00 reads only what the screen needs, like STDIN mode
; always did:
;   - Init captures just the first view (LoadFirst: lines 0..22 into
;     the vCache slots, vPos included) and opens the file through the
;     DOS long-filename API when the volume supports it (AX=71A0h
;     probe on the file's drive, AX=716Ch open, AX=7160h CL=02h
;     canonical LONG name for the title; every call falls back to the
;     classic AH=3D00h / AH=60h form when it answers 7100h), so names
;     beyond 8.3 open on LFN volumes.
;   - totLines becomes "highest line DISCOVERED so far": ScrDn at the
;     frontier reads the next line and grows the count (the STDIN
;     growth code, now shared); eofSeen marks the moment the frontier
;     read hit real EOF, which makes totLines final. DrwCnt's cold
;     repaints grow totLines too (rowCnt), so Goto/End/wrap toggles
;     rediscover honestly instead of pre-scanning.
;   - End and Goto walk from BOF ON DEMAND through the new WalkMax
;     (consume-mode, CachePos ring, progress bar live per 32 KiB
;     block, ESC aborts through FillBuf's walkMode peek + escHit) and
;     position the view from the walk's own cache - ONE pass, no
;     second GoLine walk. WalkMax counts the trailing partial line
;     (curPos vs the last recorded start) so the count is exact.
;   - The progress bar (ShowProg) is now the position gauge:
;     curPos*20/fileSize, painted by every FillBuf refill - it tracks
;     real reading instead of a pre-scan. The "L:NNNNN" load counter
;     and the completion hold (barCells) retire with the pre-scan;
;     while the total is unknown the count reads "Line N/M+" and the
;     key hints stay put.
;   - Review fixes carried in: HexDraw pads the 3 cells the ASCII
;     gutter leaves short (74 of 77 - stale chars on Alt+H); Home in
;     STDIN mode resets hPos like the file branch; Alt+Y repaints
;     only when GotoBm really repositioned (and GotoBm returns AL=1
;     in hex mode, AL=0 when no bookmark - both were broken).
;   - Simplifications: the seven PopAsk+DoSearch blocks are one
;     ASKSEARCH macro; the five 32-bit pair compares (Home, End hex,
;     DrwUp1, DrwDn1, DrwCnt) are one CMP32J macro; W no longer
;     recounts (totLines is rediscovered); AtoU32's
;     8086 high-word multiply is FastIMul 10 (the low word keeps MUL:
;     lo*10 needs 20 bits - the FastIMul-everywhere draft lost the
;     carry into the high word and parsed 100000 as 34464).
;   - Data: the state block is reordered so every DWORD sits on an
;     even offset, the BSS tail is padded to an even BSSBASE and
;     lBuf lands on fName+66 (all slot buffers word-aligned); tBuf is
;     264 bytes (the 7160h/CL=02h long-name buffer needs 261). A 1-3
;     NOP pad (not ALIGN 4 - see 267) sits before RdLine's @@sw/@@fw
;     and WrCntRow's @@pp/@@p on the 386 build. -Zp/-Sp/-G were
;     evaluated and rejected: no STRUCT, .model tiny COM, no INVOKE -
;     they change nothing here.
;   - First ASMC 2.41 pass surfaced two directive quirks, both fixed:
;     ALIGN 4 is illegal in a .model tiny segment (A2189, _TEXT is
;     BYTE-aligned) and IF rejects $ (A2026), even parked in an equ.
;     The pads are counted from same-segment OFFSET DIFFERENCES
;     against ORGSTART (offset 100h, even) - no ALIGN, no IF, no $.
;     The -0/-3 battery is still pending before production use.
;
; Revision 3.10 audit (276; size and dedup pass, behavior-neutral):
;  276. AUDIT PASS: CountFull's @@ceof ghost-entry write IS CachePos -
;       it calls it now. walkMode was write-only since 3.01 (FillBuf's
;       ESC peek moved to WalkMax's loop) and progSize duplicated
;       fileSize since 3.00 - both deleted. ShowInfo parks 5700h's
;       CX/DX in registers (U2A's uses preserves them, the contract
;       fix 216 already trusts) instead of the svDate/svTime slots.
;       Main's five collapsible ".else xor al,al" tails hoist their xor
;       (the ten guards that READ AL or carry stay put: fix 232 is the
;       contract). The literal ring masks name their constants
;       (CACHE_MSK / VPOSN); the seven clamp sequences are one CLAMP32
;       macro; the fName/sSTDIN selector is SRCNAME. The nine explicit
;       curPos zero pairs ride CLR32 (identical bytes on 8086, mov
;       dword ptr on 386: 3 each); every 32-bit load/store rides new
;       GET32/SET32 and the five manual mem-to-mem copies ride CPY32
;       (byte-identical on 8086, CPY32's mov eax on 386); a dead
;       test dx,dx before an unconditional jmp is gone; the PopUp/
;       PopAsk save/restore/geometry/border blocks are the SaveBox/
;       RestBox/PopCorner/BoxTop/BoxBot macros (identical bytes; the
;       fix-173 park rides an IFNB parameter). Net: about 77 image
;       bytes on 8086 (32 more on 386) and 112 source lines. NOTE -
;       the ".if is SIGNED"
;       rule of 93/129/140/149/208 is obsolete for ASMC 2.22+ (hll.asm
;       emits unsigned branches unless .IFS or MT_SIGNED): the
;       hand-coded cmp/jb sites stay (correct and portable), only this
;       note is new.

; Revision 3.00 changes (261-275; the on-demand reader):
;  261. LoadFirst replaces CountLines: the init pass captures ONLY the
;       first view (lines 0..22 into the vCache slots + vPos entries)
;       and arms vcValid/vcTop - Main's first paint costs zero I/O.
;  262. NO bare ".break .ifnz" anywhere in the new code (the 2.14
;       ASMC+SMART.INC polarity clash): every loop exit is a full
;       ".break .if (!al)" form or a raw jnz.
;  263. GotoBm RETURNS the repaint flag: AL=1 only when it really
;       moved; the missing-bookmark path answers AL=0 (the entry scan
;       code used to leak into "or moved,al" - a phantom full repaint)
;       and the hex path reports too. Main's .case 15h drops its own
;       "mov al,1".
;  264. DrwCnt's cold repaint GROWS totLines: rowCnt counts the lines
;       the rebuild proved and the total only goes up (CX:AX only -
;       DX carries the live vPos index). LoadFirst's per-iteration
;       SAVEPOS tmpPos was dead (VPSTORE reads curPos directly) - gone.
;  265. DrwSt and ShowInfo: while isFile && !eofSeen the count gets a
;       '+' suffix (the total is not final). The key hints STAY - the
;       first build traded them for the position bar and the status
;       read incomplete; the bar is transient I/O feedback painted by
;       FillBuf's refills only (ShowProg is no longer called here).
;  266. HexDraw pads the 3 cells the ASCII gutter leaves short (74 of
;       77 columns): the tail kept stale characters from the previous
;       frame (the fix-223 class).
;  267. The dword hot loops of WrCntRow (@@pp/@@p) and RdLine
;       (@@sw/@@fw) get a 1-3 NOP pad to a 4-byte boundary, 386 build
;       only - one cache line per loop. ALIGN 4 itself is ILLEGAL
;       (.model tiny's _TEXT is BYTE-aligned, ASMC A2189) and ASMC's
;       IF rejects $ even parked in an equ (A2026), so the pad count
;       is a same-segment OFFSET DIFFERENCE against ORGSTART (a true
;       constant - the Init clear uses one as an immediate), parked
;       in the redefinable PADN; db 0 dup() emits nothing.
;  268. AtoU32's 8086 HIGH-word multiply is FastIMul 10 (CX <= 0FFFh,
;       exact, ~9x faster than MUL r16); the LOW word keeps MUL -
;       lo*10 needs 20 bits and the carry into the high word is the
;       add/adc (a FastIMul there parsed "100000" as 34464).
;  269. DrwUp1/DrwDn1/DrwCnt's vc-cache pair compares go through CMP32J
;       (the vcTop loads into BX/CX are gone; the macro reads memory).
;  270. W no longer recounts: wrap toggling resets the view and the
;       discovery state (CLR32 totLines + eofSeen=0 on a file) - the
;       next scroll re-proves the lines it shows.
;  271. The Init-cleared state block is reordered dwords/words/bytes:
;       every 32-bit pair on an even offset, no padding wasted.
;  272. The BSS tail is padded to an even BSSPAD (the 267 PADN
;       idiom) and lBuf lands on fName+66 (all slot buffers word-
;       aligned); tBuf grows 128->264 for the 261-byte LFN truename
;       buffer.
;  273. DoSearch's forward early-exit ("start >= totLines: not found")
;       is gated on eofSeen - with a discovered total a search past
;       the frontier must scan, not report "not found" unread.
;  274. ShowProg reloads the progSize PAIR before NRM32 (the zero test
;       left only AX live; DX was garbage - caught in the review pass).
;  275. End with the total FINAL (eofSeen) positions through GoLine -
;       the walk covers target-23 lines, fewer than the draft's full
;       WalkMax pass; WalkMax stays for the unknown-total case (and
;       Goto, whose limit may lie past the frontier).
; 2.14: THE 2.13 FREEZE WAS A SMART.INC V3.X + ASMC HLL CLASH - with
; SMART.INC v3.4+ renaming the conditional jump mnemonics
; (option renamekeyword), ASMC emits the two bare-flags breaks
; ".break .ifnz" (Main's poll and ReadKey) with INVERTED polarity:
; they jump when the BIOS ring is EMPTY, so the poll calls ReadKey
; with no key waiting, ReadKey consumes a phantom word (AX=0, the
; head advances past the tail) and the ring then reads non-empty
; forever - the very next poll spins in the INT 28h idle loop and
; the machine freezes right after the first paint ("arranca, carga
; el archivo y se queda bloqueada"; v2.43-era builds were immune,
; the include position makes no difference, and SMART v3.x cannot be
; included inside .code at all - its ??jxx escapes only assemble
; outside a segment). Both breaks are now raw "jnz @F" - the raw
; mnemonic rides the __Jcc macro, whose polarity is always right
; (verified in the listings: 74->75 at both sites, all four build
; combinations). AskPaint's "jcxz @@bl" also died in the 386 build
; (A2075 "jump destination too far : by 3 bytes" - the "la version
; 386 falla" report): ASMC's multi-pass sizing of a forward JCXZ
; misjudges the +8-byte distance under the SMART v3.x renames, and
; JCXZ has no near form to relax into. It is now "or cx,cx / jz
; @@bl" - the flags are dead after the mov, and the jz rides the
; __Jcc extended form, which is always encodable. Both builds
; re-assembled with ASMC 2.41 (-0/-3) against SMART.INC v2.43 AND
; v3.5, and the full emulation battery (text, hex and STDIN, 8086
; and 386) passes clean.
; 2.13: THE 2.12 DEAD-INSTRUCTION SWEEP DROPPED LIVE CODE - caught by
; the Unicorn runtime battery (which the 2.12 pass did not run): PgDn's
; cold repaint parsed its rows over the PSP and the CODE image again
; (DrwCnt's SLOTPTR reload was classed dead while BX still held the
; MOD32 divisor 23 - one PgDn, dead, the original hang report back),
; a hex dump whose hexRows lands exactly on 2^28 paged forever (the
; shl x16 wraps its top bit to 0), and Goto parsed its target through
; the zeroed AL ("300" jumped to 256). All restored; both builds
; re-assembled with ASMC 2.41 against SMART.INC v3.6 and the full
; emulation battery (text, hex and STDIN, 8086 and 386) passes clean.
; 2.12: THE SEARCH JUMPED TO LINE 0 - @@found read its 32-bit walk count
; from SeekSoft's clobbered AX/DX (the fix-190 class, back since the 2.10
; rewrite): with curPos = 0 every SeekSoft exit returns AX = 0 and DX = 0,
; so the walk never walked and every successful F/S/A/F3/`/'/v/F9 hit
; showed the file top labelled as the match line, curLine and the reader
; desynced for every scroll that followed. The positioning block now
; simply calls GoLine (fix 253), Home stops discarding a still-valid view
; cache (254), and the dead-instruction sweep removes AskPaint's reloaded
; CX (255) and the last two mov reg,0 leftovers (256). Both builds
; re-assembled with ASMC 2.41 (-0/-3) and every change verified in the
; listings.
; 2.10: THE 65.535-LINE LIMIT IS GONE - the line numbers (curLine,
; totLines, vcTop, bmLine) are 32-bit like curPos always was, the scan
; counts to the true EOF, and hex mode, STDIN, bookmarks, search and
; Goto ride the same width (fixes 243-252 below; one latent vc-cache
; compare bug and one latent STDIN ring-slot wrap fall out of the
; audit and are fixed). Both builds re-assembled with ASMC 2.41
; (-0/-3) and every new sequence numerically verified.
; Revision 2.02 fixes (194-198; the hex rewrite, info popup, word wrap and
; the bug-sweep):
;  194. HEX MODE WAS BROKEN (the screenshot): the 2.01 HexDraw painted
;       addresses that never incremented (all "0000"), left the top rows
;       black, and showed no ASCII gutter. The root cause was a
;       combination of: (a) the separate 23-row clear loop painted cols
;       1-77 but the per-row paint then wrote from col 1 with stosw whose
;       DI was recomputed from BP, and the address column read curPos
;       AFTER GetByte had advanced bIdx through 16 bytes (the reader's
;       curPos invariant bBase+bIdx had drifted from the row start stored
;       in @@read); (b) past-EOF rows jumped to @@skip without clearing,
;       leaving stale content; (c) DrwSt showed text-line numbers
;       (meaningless in hex mode). HexDraw is rewritten: one row per
;       iteration, clear-and-paint combined, the address is captured
;       BEFORE GetByte touches the reader, past-EOF rows are cleared to
;       spaces, and the ASCII gutter is always painted. HexB uses
;       shr al,4 (SMART.INC: native on 386, 4 shifts on 8086) instead of
;       four shr al,1.
;  195. HEX-AWARE STATUS BAR AND SCROLLBAR: DrwSt in hex mode now shows
;       "Off <byte>/<size> <pct>%" with the byte offset = curLine*16 and
;       the percentage based on hex rows (fileSize/16), not text lines.
;       DrwBar in hex mode maps the thumb to hex rows. The scrollbar and
;       status bar are now consistent with the hex view.
;  196. 'I' INFO IS A POPUP: the 2.01 ShowInfo painted a one-line "Size:
;       N Lines: N" on the status bar (and clobbered it for the next
;       repaint). ShowInfo now builds a 6-line info table (file name,
;       size, line count, position, mode) and displays it through PopUp
;       - green box, centered, any key dismisses, screen restored.
;  197. WORD WRAP IMPLEMENTED: 'W' toggles wrap mode (the 2.00 wrapOn
;       flag was vaporware - fix 182 removed it as dead). When wrap is
;       on: hPos is locked to 0, RdLine caps each line at LINEWID chars
;       (the store capacity check uses LINEWID instead of LBUFCAP), and
;       the @@sful path returns immediately (AL=1) without consuming the
;       rest of the logical line - so each visual row is a separate
;       cache/count entry. CountLines recounts visual rows when wrap is
;       toggled. Left/Right/Ctrl+Left/Ctrl+Right are disabled in wrap
;       mode. The cache, scroll ring and navigation all work with visual
;       rows transparently.
;  198. MOUSE RELEASE-WAIT INVERTED (found in the 2.02 code review): the
;       scrollbar drag's @@wr loop tested "test bl,1 / jz @@wr" - jumping
;       back when the button was RELEASED (ZF=1) and exiting when PRESSED.
;       This inverted the intent: the click auto-repeated (the poll saw
;       the button still down and re-fired) and could hang if the user
;       released mid-Draw. "jnz @@wr" loops while pressed and exits on
;       release, matching the comment.
;  199. ScrDn HEX MISSING CARRY CHECK: the hex branch of ScrDn did
;       "add ax,linesVis" without testing carry - the text branch has
;       "jc @@s" but the hex branch omitted it. For curLine near 65535
;       the add wraps to a small value, the EOF guard passes, and ScrDn
;       advances curLine until it wraps to 0 (the view jumps from bottom
;       to top). "jc @@s" is added after the add.
;  200. DEAD srSave2 REMOVED: DoSearch's "SAVEPOS srSave2" at @@cont was
;       write-only (never read - the post-hit walk re-derives the position
;       from curPos=0/SeekSoft). The 4 mov instructions per scanned line
;       and the srSave2 dd 0 declaration are gone.
;  201. POPASK CX RELOAD ORDER: INT 33h AX=1 (show mouse) sat between
;       the CX=askCnt reload and ret. The MS driver preserves CX but some
;       clones don't - the reload now comes AFTER the INT 33h so the
;       return value is safe regardless of the driver.
;  202. Version 2.02; the image stamp is "<4VIEW202>". SMART.INC stays
;       at v2.43.
;
; Revision 2.02b fixes (208-213; the comprehensive review pass):
;  208. SIGNED COMPARISON IN DoSearch (CRITICAL): the forward-search
;       guard ".if (ax >= totLines)" was SIGNED - ASMC's .if generates
;       jge. When totLines >= 32768 (negative signed), the test
;       "positive >= negative" was always true, so the forward search
;       silently reported "not found" on any file with >= 32768 lines
;       without scanning a single line. Changed to cmp/jae (UNSIGNED),
;       joining the discipline of fixes 23/31/93/129/140.
;  209. DetectBinary BUFFER OVERFLOW (CRITICAL): DetectBinary probed
;       up to 512 bytes into hxBuf, but hxBuf was only 16 bytes - the
;       remaining 496 bytes overflowed into infoBuf and 16 bytes past
;       BMEMTOP into free RAM. Non-fatal by luck of layout (infoBuf is
;       write-before-read, the tail is free RAM), but a latent crash.
;       hxBuf is now 512 bytes (infoBuf pushed forward accordingly,
;       stack still > 6KB).
;  210. HexDraw CARRY LOSS (robustness): "add ax,bp" followed by
;       "xor dx,dx" - XOR clears CF, so if curLine+bp overflowed 65535
;       the carry was lost and DX:AX got the wrong 32-bit offset.
;       Currently safe (curLine bounded to <= 65512), but fragile if
;       a future change lets curLine reach 65535. Changed to "mov dx,0
;       / adc dx,0" which preserves and propagates the carry.
;  211. DEAD CODE: AtoU's "inc cx" incremented the multiplier (10->11)
;       not the digit counter - "mov cx,10" reset it each iteration.
;       PopAsk's "mov popLines,2" was write-only (PopAsk doesn't call
;       PopUp). Both removed.
;  212. HEXROWS MACRO: the (fileSize+15)/16 computation was duplicated
;       4 times (Main End, MousePoll, DrwBar, DrwSt) with 4 different
;       @@ label names (@@hs, @@mhr, @@hdiv, @@hshft). All 4 replaced
;       by one HEXROWS macro with LOCAL labels - one source of truth,
;       no label name proliferation.
;  213. 386 LOOP OPTIMIZATION in HexDraw: the 3 hot loops (read, hex
;       bytes, ASCII) used "loop" which costs 11 cycles taken on a 386.
;       Changed to "dec cx / jnz" (2 cycles) on the 386 build, keeping
;       "loop" on 8086 (17 cycles there, beats dec+jnz's 3+16). ~3300
;       cycles saved per hex repaint on 386. Same pattern as fix 134.
;       Version 2.02b; the image stamp stays "<4VIEW202>".
;
; Revision 2.02c changes (214-217; V removal, I date/time, cleanup):
;  214. V (SHOWSTATS) REMOVED: the 'V' key showed a one-line stats bar
;       duplicating 'I' info (lines and bytes) plus the file date/time.
;       ShowStats proc, the sLines2/sDate strings, and the V handler in
;       Main are all gone. The 'V' and 'v' keys now both trigger
;       back-scan (was: V=stats, v=back-scan). The help line a15 no
;       longer mentions V.
;  215. I (SHOWINFO) ADDS DATE/TIME: the info popup now has 7 lines
;       (was 6) — line 5 shows "Date: dd-mm-yyyy hh:mm" from INT 21h
;       AX=5700h (the file's timestamp). infoBuf grows 480->560 bytes
;       (7*80), infoTab has 7 entries. For STDIN (no file handle) the
;       date line is blank.
;  216. DATE OPTIMIZATION: the svDate/svTime field extractions switched
;       from "mov cl,N / shr ax,cl" to "shr ax,N" (SMART.INC macro:
;       native on 386, N one-bit shifts on 8086 at ~2 cycles each vs
;       mov cl + shr cl at ~4+8+4N cycles — ~2.5x faster on 8086).
;       svDate/svTime are cached in BX across the U2A calls (U2A
;       preserves BX via its uses list) — saves 5 memory reads.
;  217. DEAD CODE REMOVED: DrwBar's ".if (ax>=LINES_VIS) mov ax,
;       LINES_VIS-1" clamp was unreachable — the DIV quotient is
;       bounded to 0..22 by the curLine <= eff_total-LINES_VIS
;       invariant (same class as fix 159). Also removed orphaned
;       comment after infoTab, stale "fix 180" on svDate/svTime, and
;       sLines2/sDate dead data strings.
;       Version 2.02c; the image stamp stays "<4VIEW202>".
;
; Revision 2.02d changes (218-219; Down scroll speed and Info reorder):
;  218. DOWN SCROLL WAS 2x SLOWER THAN UP: ScrDn called RdLine in STORE
;       mode (~44 cycles/byte on 8086) to advance the reader past the
;       current line — but ScrDn only needs the line START position
;       (for the EOF check), not the text. ScrUp's fast path did ZERO
;       RdLine (just popped the position cache). The asymmetry: Up = 1
;       RdLine (DrwUp1 only), Down = 2 RdLine (ScrDn + DrwDn1).
;       Fix: ScrDn's RdLine now runs in CONSUME mode (cntMode=1,
;       ~22 cycles/byte) — 2x faster. Down is now 1 consume + 1 store
;       vs Up's 0 + 1 store, a much smaller gap.
;  219. INFO POPUP REORDERED: lines are now File, Size, Date, Lines,
;       Position, blank, Mode (was File, Size, Lines, Position, Date,
;       blank, Mode). Date is now in position 3 — more logical grouped
;       with the other file metadata (Size).
;       Version 2.02d; the image stamp stays "<4VIEW202>".
;
; Revision 2.02e optimizations (220-222; the 386 hex-mode speed pass):
;  220. HEXROWS MACRO USES NATIVE 32-BIT SHIFT ON 386+: the macro computed
;       (fileSize+15)/16 with a 4-iteration shr dx,1/rcr ax,1 loop. On a
;       386 each RCL r/m16,1 costs ~9 cycles, so the loop cost ~44 cycles
;       per call. The 386+ path now does "mov eax,dword ptr fileSize /
;       add eax,15 / shr eax,4 / cmp eax,0FFFFh / jbe / mov eax,0FFFFh"
;       - one native 32-bit load and one immediate shift, ~15 cycles.
;       Called from DrwBar, DrwSt, MousePoll and End (4 sites), the save
;       is ~120 cycles per hex-mode frame. The 8086 path is untouched
;       (it has no native 32-bit shift). The 386 path also clobbers fewer
;       registers (only EAX vs AX+DX+CX on 8086), which all 4 call sites
;       already tolerate.
;  221. HEXDRAW OFFSET COMPUTATION USES NATIVE 32-BIT OPS ON 386+: the
;       per-row byte offset (curLine+bp)*16 was computed with "add ax,bp /
;       mov dx,0 / adc dx,0" (to catch 16-bit overflow into DX) then 4
;       "shl ax,1 / rcl dx,1" pairs - 8 shift instructions plus the carry
;       propagation, ~50 cycles per row on a 386 (RCL is ~9 cycles there).
;       The 386+ path now does "movzx eax,word ptr curLine / movzx edx,bp /
;       add eax,edx / shl eax,4" - 4 instructions, ~12 cycles. The MOVZX
;       zero-extends both operands to 32 bits, so the add cannot overflow
;       and no carry propagation is needed. One "cmp eax,dword ptr fileSize"
;       replaces the 3-instruction 16-bit compare chain. ~40 cycles saved
;       per row, ~920 per 23-row hex frame. The 8086 path keeps the
;       shift-and-rcl chain (no native 32-bit ops available).
;  222. REDUNDANT PUSH CX/POP CX AROUND GETBYTE REMOVED: the read loops in
;       HexDraw (16 bytes) and DetectBinary (512 bytes) wrapped GetByte in
;       "push cx / call GetByte / pop cx" to protect the loop counter.
;       GetByte has no USES clause but only touches BX and AX internally;
;       its one callee (FillBuf) has "uses bx cx dx" so CX survives the
;       whole call chain. The push/pop was dead weight - 4 bytes and ~30
;       cycles per loop iteration removed (2 stack accesses + 2 memory
;       accesses per call). DetectBinary's 512-iteration loop saves ~15K
;       cycles per file open; HexDraw's read loop saves ~480 cycles per
;       hex frame. Verified by register-flow analysis of GetByte and
;       FillBuf: no path through GetByte loads or stores CX.
;       Version 2.02e; the image stamp stays "<4VIEW202>".
;
; Revision 2.02f changes (223-230; the review pass - two latent reader
; bugs, two edge bugs in the 2.00 UI code, and four optimizations.
; Both builds re-verified by source review; SMART.INC stays at v2.43,
; it needed no change):
;  223. POPASK/ASKPAINT PAINTED STALE CHARACTERS: AskPaint scanned the
;       buffer for the NUL terminator, but the NUL is only written at
;       @@done (Enter) - never while editing. After a Backspace the
;       deleted character stayed on screen (the length byte said 2,
;       the display said 3), and reusing a buffer from a previous
;       prompt (srPat is shared by every Find/Scan/Goto call) showed
;       the old text's tail behind the new typing: type "C" into a
;       buffer that held "AB\0" and the box showed "CB". AskPaint now
;       paints EXACTLY askCnt characters and pads the rest.
;  224. THE PC/XT TYPEMATIC GUARD READ THE WRONG TABLE BYTE: INT 15h
;       AH=C0h returns ES:BX -> a table whose WORD at offset 0 is its
;       own LENGTH and whose MODEL byte sits at offset 2 - the 1.35
;       read ES:[BX], i.e. the length's low byte (8 or 10 on every
;       BIOS that implements the call). "cmp al,0FDh / jae" therefore
;       NEVER took the PC/XT/PCjr exit (8 < 0FDh always) and the AT
;       typematic call (INT 16h AX=0305h) ran on exactly the machines
;       the guard was written to exclude. ES:[BX+2] reads the model.
;  225. RDLINE'S UNGET curPos ADJUST WAS A 16-BIT DEC: "@@dones"
;       computes curPos = bBase+bIdx (32-bit, exact) then, when the
;       unget slot holds a peeked byte, "dec word ptr curPos" - DEC
;       does not borrow into the high word, so a curPos whose LOW
;       word is 0 (bBase+bIdx landing exactly on a 64 KiB boundary -
;       needs a file over 64 KiB with a CR at boundary-1 followed by
;       a non-LF) wrapped to ...FFFF with the high word UNTOUCHED:
;       curPos jumped 64 KiB forward and the next SeekSoft served
;       garbage. The adjust is now sub ax,1 / sbb ax,0 on the pair.
;       All hFull paths keep bIdx >= 1 (GetByte post-read states),
;       so nothing else changes.
;  226. RDLINE'S SLOW PATH (unget slot) IGNORED WRAP MODE: the entry
;       capacity was LBUFCAP (254) unconditionally, so with a pending
;       unget byte the wrap build stored up to 254 chars into ONE
;       visual row - the display paints only LINEWID (77) of them and
;       the rest of the logical line was silently eaten instead of
;       becoming the next visual row. The entry now caps CX at
;       LINEWID when wrapOn, and the full-row exit ungets the byte
;       that would overflow (dx=1, like @@sful) instead of consuming
;       it. Non-wrap behavior unchanged.
;  227. HEXDRAW READS THE ROW WITH ONE BLOCK COPY (OPT): the 16-byte
;       read loop paid 16 GetByte calls (call+ret + the bIdx/bLen
;       tests each, ~40 cycles per byte on an 8086). When bLen-bIdx
;       >= 16 (the usual case: SeekSoft just rewound inside the
;       block) the row is copied straight from bBuf with one BLKCP
;       and bIdx += 16 - the exact state GetByte would leave. The
;       GetByte path remains for the block edge, the refill and the
;       EOF padding: ~480 cycles less per hex row on an 8086
;       (~11K per 23-row frame), ~700 on a 386.
;  228. SCRDn's HEX X16 WITHOUT MUL (OPT): "mov bx,16 / mul bx" cost
;       ~118 cycles per scrolled line on an 8086; the 8086 build now
;       shifts (xor dx,dx + four shl/rcl pairs, ~19 cycles). The 386
;       build keeps MUL (the chain costs the same there). BX and CX
;       untouched in both: fix 191's PgDn contract holds.
;  229. DRWST'S HEX OFFSET GOES THROUGH FastMul 16 (OPT): the
;       hand-written xor/shl/rcl chain is exactly what FastMul 16
;       emits on the 8086 (byte-identical), while the 386 build gets
;       the native movzx/shl/shld - 3 instructions instead of 8.
;  230. MATCHSTR'S UPCASE CALLS INLINED (OPT): case-insensitive
;       matching paid two CALL/RET per compared character (~40 cycles
;       per char on an 8086) for every character of every scanned
;       line. The upcase logic is inlined (one xchg between the two
;       halves); the UpCase proc had no other caller and is gone.
;       Version 2.02f; the image stamp stays "<4VIEW202>".
;
; Revision 2.02g changes (231-242; the review pass - one real bug, the
; fix-32 repaint discipline extended to the ASCII-guarded keys, and the
; uses/smart.inc simplification sweep. Both builds re-assembled with
; ASMC and diffed against 2.02f; SMART.INC stays at v2.43 byte for
; byte - it needed no change, re-verified on the 8086/186/286/386
; targets):
;  231. ALT+Y CORRUPTED A PIPED STDIN (CRITICAL): GotoBm was the one
;       GoLine caller that never checked isFile, and GoLine's walk
;       reads through RdLine - in STDIN mode that CONSUMES the pipe.
;       SeekSoft is a no-op for a pipe and curPos=0 does NOT rewind it
;       (the DOS pointer stays where the last frontier read left it),
;       so Ctrl+Y + Alt+Y ate up to curLine lines of the stream and
;       left curPos at the walk's end: the next frontier ScrDn
;       appended lines from far ahead of the stream while totLines
;       lagged behind - the ring and the view disagreed with the pipe
;       from then on. Bookmarks need a seekable file (they always
;       were a file-view feature, like the scrollbar thumb): both
;       handlers - Ctrl+Y mark and Alt+Y recall - now answer AL=0 in
;       STDIN mode, so the key costs no repaint either.
;  232. PHANTOM FULL REPAINTS ON THE GUARDED KEYS (the fix-32
;       discipline): every .case that tests AL left the keystroke's
;       ASCII code live when the guard failed - or moved,al then saw a
;       nonzero AL and Main ran a pointless full Draw. Hit by plain
;       P/A/H/Y (scan 19h/1Eh/23h/15h with an unhandled AL) and by
;       every Ctrl+ variant whose control code is not a handler: Ctrl
;       +F/S/^/V/I/G/W/A (~10 ms per keypress on an 8088: 23 rows of
;       WrCntRow for an unchanged screen). All eleven guarded cases
;       now zero AL on the guard-miss path; the eight PopAsk callers
;       that returned a bare ASCII on an EMPTY prompt (F then ESC
;       repainted the view it had just restored) zero it before the
;       count test too; and the plain-A-with-no-pattern case (.case
;       1Eh with srValid=0) is covered by the same .else.
;  233. 'W' IN HEX MODE PAID A FULL TEXT RE-SCAN: wrap has no effect
;       on a hex dump, but the W handler re-ran CountLines over the
;       whole file anyway - on an 8088 that is ~1.8 s per 385 KB for a
;       toggle that changes nothing on screen. W now answers AL=0
;       while hexMode is set (the wrap flag stays as the text mode
;       left it, so the toggle order W/Alt+H/W keeps its meaning in
;       text mode).
;  234. FIVE PROCS MOVE TO THE USES FORM: MatchStr, DoSearch, ShowInfo,
;       PrintFile and DetectBinary carried hand-written push/pop
;       blocks (5-7 registers, popped in reverse at the single exit).
;       proc uses emits exactly the same prologue and epilogue at the
;       same points (all five have ONE ret) - the images are
;       byte-identical, ~60 source lines shorter, and the save sets
;       can never drift out of sync with the restore sets again (the
;       fix-186 class of hazard).
;  235. THE END CLAMP IS SUB/JAE: the totLines<=LINES_VIS branch
;       (cmp/ja @F/xor/jmp @@endset) collapses to sub ax,linesVis /
;       jae @@endset / xor ax,ax - the borrow IS the "file fits the
;       screen" case, the fix-102 form. 5 bytes less, one branch less,
;       totLines==23 still clamps to 0.
;  236. DEAD JUMPS AND LABELS: RdLine's @@ssk (jmp @@ssk followed by
;       @@ssk: jmp @@slowin - a jump to a jump; the only @@ssk
;       reference was the first jmp) and AskPaint's @@pd2 (never
;       targeted) are gone.
;  237. POPASK'S KEY LOOP IS ONE .IF CHAIN: three back-to-back .if
;       blocks with jmp @@in between them become .if/.elseif/.elseif/
;       .else - the same compares in the same order (0Dh, 1Bh, 08h,
;       then the insert), no chained jumps.
;  238. SHOWHELP DROPS ITS PUSH CX: the per-line push cx/pop cx/dec cx
;       guarded CX against a body that only calls INT 21h AH=02h
;       (which preserves CX) and LODSB - dead weight since 1.00. The
;       loop is .repeat/.untilcxz now (DEC/JNZ at the bottom), 4 bytes
;       less and one memory write less per help line (the fix-101/222
;       class of dead saves).
;  239. SCRDn'S HEX X16 GOES THROUGH FastMul 16 (OPT): the if USE386
;       mov bx,16/mul bx else xor dx,dx + four shl/rcl pairs block
;       becomes one macro call. The 8086 expansion is byte-identical
;       to the chain it replaced (fix 229's finding), and the 386
;       build gets the native movzx/shl/shld - ~7 cycles instead of
;       the ~9-22 of MUL r16 (fix 228 kept MUL only because the shift
;       chain was what the macro emitted back then). BX and CX stay
;       untouched on both builds: fix 190/191's PgDn contract holds.
;  240. ATOU MULTIPLIES WITH FastIMul 10 (OPT): acc*10 was mov cx,10 /
;       mul cx - ~130 cycles per digit on an 8086 (MUL r16 is 118-133)
;       for a parser that runs once per Goto. FastIMul ax,bx,10 emits
;       mov ax,bx + two shl + add + shl (~14 cycles, BX/DX preserved),
;       so the digit parks in DX and BX keeps the accumulator - the
;       xchg pair is gone too. CX now counts the typed digits
;       explicitly (inc cx): the old "mov cx,10" multiplier doubled as
;       the "was anything typed" test input (fix 211's note); the
;       test at @@d reads the counter, so a typed "0" or "10" still
;       reports digits-present. ~9x faster per digit and 2
;       instructions less; the GoLine walk that follows dwarfs it, but
;       the parser is simpler and MUL-free.
;  241. DETECTBINARY'S 5% THRESHOLD GOES THROUGH FastIMul 20 (OPT):
;       mov bx,20/mul bx cost ~120 cycles per file open on an 8086;
;       FastIMul ax,dx,20 is mov ax,dx + three shl + add + shl (~16
;       cycles), DX survives (it is the count being scaled) and BX is
;       no longer touched at all. 386: the same chain vs MUL r16 -
;       5 instructions either way, 2 registers fewer.
;  242. ASKPAINT ZEROES SI WITH XOR (1 byte and 1 cycle less per
;       paint) and loses the @@pd2 label. Version 2.02g; the image
;       stamp stays "<4VIEW202>".
;
; Revision 2.10 changes (243-252; THE 65.535-LINE LIMIT IS GONE - the
; line numbers ride the same 32-bit discipline curPos has had since
; 1.00, one real cache bug falls out of the audit, and both builds
; re-assembled with ASMC and reviewed instruction by instruction in
; the listings; SMART.INC stays at v2.43 byte for byte - it needed no
; change, re-verified on the 8086/386 targets):
;  243. THE LINE NUMBERS ARE 32-BIT: curLine, totLines, vcTop and
;       bmLine are DWORDs now, and the 65.535-line saturation retires.
;       CountLines counts to the TRUE EOF (the ".break .if
;       (totLines==0FFFFh)" guards of fix 10 are gone: lines <=
;       fileSize <= 0FFFFFFFFh is representable, the 16-bit INC could
;       wrap, the 32-bit one cannot - the guard protected an overflow
;       that no longer exists). Every "16-bit wrap" guard that fix 10
;       and the 2.02 fixes seeded on top of it dies with it, each one
;       PROVEN dead rather than kept out of fear: ScrDn's hex/text
;       "jc @@s" (curLine+23 cannot overflow 32 bits - curLine <=
;       totLines-23 <= 2^32-24), ScrDn STDIN's "inc ax / jz @@s" (the
;       ring and EOF bound every advance), DrwUp1's "mov bx,curLine /
;       and bx,31" vPos index (line mod 32 lives in the low 5 bits of
;       the low word - a 16-bit load is exact for any 32-bit line).
;       The capture-time compares of CountLines (totLines < LINES_VIS)
;       stay 16-bit on purpose: totLines is 0..23 there, the low word
;       IS the value.
;  244. THE VC-CACHE HOT TESTS COMPARED AN ADDRESS, NOT A VALUE (a
;       real bug, found by the 2.10 audit): fix 183 moved ".if
;       (vcValid && vcTop==curLine+1)" onto a register for the vcValid
;       half, but ASMC parses "ax==curLine+1" as AX against the MEMORY
;       WORD AT ADDRESS curLine+1 - the high byte of curLine glued to
;       the low byte of totLines - not as vcTop == curLine+1. The
;       listing proves it: "3B 06 0101" = cmp ax,[curLine+1]. The hot
;       paths of DrwUp1 (vcTop == curLine+1) and DrwDn1 (vcTop ==
;       curLine-1) have therefore compared garbage since fix 64: they
;       never fired, every Up set vcValid=0 and the next Down paid a
;       23-row cold rebuild instead of the 1-parse slide (the view
;       stayed CORRECT - the cold path is - it just never was hot).
;       Both tests are explicit 32-bit pair compares now (vcTop vs
;       curLine+1 / curLine-1, computed in registers, unsigned words,
;       fix 183's discipline finally complete).
;  245. 32-BIT RING AND SLOT ARITHMETIC: RingPaint, DrwCnt, DrwDn1's
;       cold fill and DrwUp1's STDIN path take curLine mod ringN
;       through the classic two-DIV remainder (hi word / divisor, then
;       (hi mod divisor):lo / divisor - no #DE is possible because the
;       first remainder is < the divisor; the new MOD32/MODPAIR32
;       macros carry the pattern, the 386 build takes the native
;       32-bit div). THE AUDIT ALSO FOUND A LATENT 16-BIT WRAP: DrwDn1
;       computed the STDIN bottom slot as (curLine+22) mod 46 from a
;       16-bit ADD that wraps above line 65.513 - the bottom row
;       landed in the WRONG ring slot on pipes that long (2.02 carried
;       it since fix 85; unreachable while curLine saturated at
;       65.534? No - 65.513 < 65.534, it WAS reachable, just never
;       exercised). The pair add + MODPAIR32 is exact. The 386 MOD32
;       form was caught in the listing review: a plain "div bx" demands
;       the quotient in AX and would #DE past line 23*64K - it is a
;       32-bit DIV with BX zero-extended now (the quotient always
;       fits).
;  246. HEXROWS IS 32-BIT: the macro returns DX:AX = the true row count
;       and the 65.535-row cap is gone - hex rows ride the same 32-bit
;       curLine (<= 2^28+1 rows for any DOS file, no saturation
;       anywhere). The count is built as size>>4 + one row when a
;       partial row remains - the literal (size+15)>>4 would wrap the
;       32-bit ADD for files over 4 GB-16 (the +15 carry needs a 33rd
;       bit; the ceil form is exact for EVERY size the DOS seek can
;       report). All four call sites (Main End, MousePoll, DrwBar,
;       DrwSt) take the pair.
;  247. THUMB AND PERCENT MATH: the 386 build multiplies and divides
;       natively (MUL r32 one-op + DIV r32: curLine*22/(tot-23) and
;       curLine*100/tot are EXACT for any 32-bit line - the quotients
;       are <= 22/100 so no #DE; MUL, not IMUL: a curLine >= 2^31 is
;       negative SIGNED and the one-op IMUL would produce the signed
;       64-bit product, garbage for the DIV). The 8086 build normalizes the
;       DIVISOR with the fix-86 shift (new NRM32/SHRBY macros) and
;       keeps FastMul 22/100 + DIV r16 - the thumb cell and the
;       percent digit may sit 1 off the exact value on >65.535-line
;       files (display-only: the navigation math below stays exact).
;       DrwSt's byte offset is curLine<<4 through a pair shift - the
;       old FastMul 16 would have truncated the 32-bit multiplicand.
;  248. THE SCROLLBAR CLICK IS EXACT ON BOTH BUILDS: MousePoll maps
;       the clicked row to target = row*(total-23)/22, whose product
;       needs up to 37 bits. The new MAPROW macro builds the product
;       as THREE words (row*TH, row*TL, one carry - the top word is
;       provably < 22) and divides with two DIV r16 - the exact
;       inverse of the thumb placement, no normalization, on the 8086
;       too. (DrwBar's display may be 1 off on the 8086; the click
;       still lands on the row the REAL formula says, and the next
;       paint puts the thumb within one cell of the click.)
;  249. THE PROGRESS-BAR ESTIMATE (fix 166) RETIRES: it existed to
;       predict where the 65.535 saturation would stop the scan - the
;       scan now always reaches EOF, so the bar honestly covers the
;       whole file. estDone and EST_AT are gone. ShowProg's running
;       "L:NNNNN" counter goes 32-bit: U2A32 into a 6-digit field
;       (columns 52..57 - the bar starts at 58), saturating at
;       999999 during the load (DrwSt shows the full number after).
;       The two shift loops become NRM32/SHRBY - byte-identical
;       expansions, 4 source lines less.
;  250. GOTO PARSES 32-BIT: AtoU32 replaces the 2.00 AtoU (whose only
;       caller it was - the dead 16-bit proc is removed). The parse
;       saturates instead of wrapping: past 0FFFh in the high word the
;       *10 would leave 32 bits, so the value sticks at 0FFFFh:0FFFFh
;       and the clamp lands on the file's last top line (the old
;       16-bit parse turned a typed "100000" into 34464 and jumped
;       there; now everything past ~2.7e9 clamps to the end, exact
;       below that). GoLine and DoSearch walk with CX:SI pair counts
;       (CachePos touches only AX/BX/DX, RdLine preserves SI - no
;       contract change) - one DEC guarded the 65.535-line walk cap.
;       DoSearch's absolute counter rides DI:BP with the match line in
;       the new srLine dd (BP could not hold 32 bits next to the
;       counter) and the ".if (di == 0FFFFh)" counter guard retires:
;       EOF ends every scan first (2^32 lines need a 4 GB file of bare
;       line endings - RdLine's AL=0 fires first). THE UNICORN BATTERY
;       THEN CAUGHT THE FIX'S OWN TRAP: AtoU32 was "proc uses bx cx
;       dx si di bp" - ASMC expands every ret with the saves' pops,
;       so the epilogue popped the CALLER's DX over the returned
;       high word and every parse read DX=0 (the fix-186 trap, alive
;       again). DX left the uses list - the machine test reads
;       DX:AX correctly now.
;  251. STATUS BAR AND INFO GO 32-BIT: DrwSt and ShowInfo print
;       curLine+1 and totLines through U2A32 (the pair add replaces
;       the 16-bit INC), the STDIN estimate is curLine+LINES_VIS with
;       the ADC the 16-bit add silently dropped, and the percent
;       branch follows fix 247. The status row budget still fits: the
;       widest 2.10 line is 71 of 80 columns.
;  252. THE 32-BIT MACRO SET: CLR32/CPY32/INC32/DEC32 (store, copy,
;       increment, decrement - one instruction on the 386, the exact
;       pair on the 8086), NRM32/SHRBY (the fix-86 normalization
;       shifts), MOD32/MODPAIR32 (fix 245) and MAPROW (fix 248) join
;       the SAVEPOS/RESTPOS house style: the call sites read like the
;       16-bit code they replaced and the CPU divergence lives in one
;       place. Version 2.11; the image stamp is "<4VIEW211>".
;
; Revision 2.13 fixes (257-260; restoring what the 2.12 sweep broke;
; every one re-verified in the emulator on real COM images, both
; builds):
;  257. DRWCNT'S SLOTPTR RELOAD IS NOT DEAD (CRITICAL, the cold
;       repaint corruption): the 2.12 sweep removed the
;       "SLOTPTR bx,offset vCache,dl" that follows MOD32 - but BX
;       enters that MOD32 as the DIVISOR (mov bx,LINES_VIS) and
;       neither the two-DIV form nor the 386 zero-extended DIV
;       writes it: BX was still 23 when the row loop stored
;       "mov wDest,bx", so wDest walked 23, 279, 535 .. 5655 - the
;       rows were parsed over the PSP and the CODE image, the
;       vCache slots stayed empty, and the first cold repaint of
;       the session (PgDn: 23 ScrDn, then Draw -> DrwCnt @@scan)
;       hung the machine - the original report's mechanism, back.
;       SLOTPTR is restored; the battery passes clean again.
;  258. THE HEX X16 CAPS RETURN (latent): the 2.12 removal argued
;       "curLine <= hexRows-23 <= 2^28, the add cannot overflow" -
;       true for the ADD, but the SHIFT still wraps: curLine+23 ==
;       2^28 exactly shl's to 2^32 = 0, EOF reads as "advance" and
;       a dump whose hexRows lands on 2^28 pages forever. Both caps
;       (EAX >= 10000000h on 386, DX >= 1000h on the pair) are back.
;  259. GOTO'S AL DISCIPLINE IS BACK: the 2.12 @@gk moved "xor
;       al,al" BEFORE the already-there compares - but AL is the
;       LOW BYTE OF AX, the target line's low word since fix 250:
;       a typed "50" compared as 0 ("already there", no jump) and
;       a typed "300" jumped to 300 AND 0FF00h = 256 (the exact
;       bug 2.11a's fix 256 measured). The xor sits after the
;       compares again, on the no-repaint path only.
;  260. END CLEARS ITS ENTRY AL again (2.11a fix 257): the no-move
;       paths (@@hno/@@endn) leave the ENTRY AL live - E0h on an
;       extended End - and "or moved,E0h" repainted the unchanged
;       view.
;
; Revision 2.12 fixes (253-256; the search positioning bug, the Home
; cache and the dead-instruction sweep; both builds re-assembled with
; ASMC 2.41 (-0/-3) and every change verified in the listings):
;  253. THE SEARCH POSITIONING WALK READ SeekSoft'S CLOBBERED AX (THE
;       fix-190 CLASS, BACK SINCE 2.10): @@found loaded curLine = srLine,
;       reset the reader (curPos = 0) and called SeekSoft BEFORE reading
;       the 32-bit walk count as "mov cx,ax / mov si,dx" - but SeekSoft
;       clobbers AX and DX, and with curPos = 0 EVERY exit returns
;       AX = 0 and DX = 0 (inside: bIdx = 0; empty: the xor; hard: the
;       curPos+2 reload and the seek's high word). CX:SI was therefore
;       0:0, the walk never walked, and every successful F/S/A/F3/`/'
;       /v/F9 hit landed the view at line 0: the status bar said "Line
;       <match+1>" while rows 1..23 showed the file top, with curLine
;       and curPos desynced for every scroll that followed (the same
;       misbehavior fix 176 fixed in 2.01 and fix 190 fixed in 1.18 -
;       the 2.10 rewrite of the block reintroduced it). THE FIX ALSO
;       SIMPLIFIES: the whole positioning block is "CPY32 curLine,srLine
;       / mov vcValid,0 / call GoLine" - GoLine IS this positioning (the
;       curPos = 0 / cCnt = 0 / SeekSoft preamble and the 32-bit walk,
;       whose count it reads from MEMORY after the SeekSoft call, the
;       fix-190 discipline); the duplicated inline walk (~60 bytes per
;       build) is gone. The curLine = 0 fast path covers a back-scan
;       match on line 0 exactly as the walk-0-iterations case did.
;  254. HOME INVALIDATED A STILL-VALID VIEW CACHE: the file-mode Home
;       handler zeroed vcValid unconditionally, so every Home paid the
;       23-parse cold rebuild even when the slots already held lines
;       0..22 (the captured first view, or any view whose vcTop is 0 -
;       fix 55's "Home costs zero file I/O" had died with the 2.00
;       rewrite of the handler). DrwCnt's "vcValid && curLine == vcTop"
;       test already picks RingPaint against the rebuild, so the store
;       was pure loss: it is gone and Home from the top screen paints
;       from the slots again (4 bytes less per build).
;  255. DEAD cx LOAD IN AskPaint: the "mov cx,40" at the entry of the
;       paint loop was reloaded from askCnt ("mov dx,askCnt / mov cx,dx")
;       before its first read - 1.03's layout needed it, fix 223's
;       exact repaint made it dead. Gone, 3 bytes less per build.
;  256. xor HOUSEKEEPING (the fix-18 rule, two leftovers): MatchStr's
;       "mov di,0" - the only mov reg,0 left in the code; xor is 1 byte
;       less and the flags are dead at both entries - and WrCntRow's
;       "mov ch,0" (xor ch,ch is the same 2 bytes, one cycle less on an
;       8086, flags dead after the jc). No behavior change.
;
; Revision 2.02a fixes (203-207; the hex hang root cause and cleanup):
;  207. HEX MODE HUNG - FastMul CLOBBERED BX (THE ROOT CAUSE): the 2.02
;       DrwBar and DrwSt hex code saved the effective total (hexRows) in
;       BX BEFORE calling FastMul, then used BX as the DIV divisor AFTER.
;       But FastMul's 8086 shift-and-add implementation uses BX as a
;       TEMPORARY register (22 = 16+4+2 needs a scratch for the original
;       multiplicand across the shift chain). The text-mode code was safe
;       because it loaded BX from a memory variable (totLines) AFTER
;       FastMul - but the hex code saved in BX BEFORE, so BX held garbage
;       at the DIV. If the garbage was 0, INT 0 (#DE) fired and the
;       viewer hung (the status bar never got repainted, the scrollbar
;       thumb never appeared, the keyboard went dead). If the garbage was
;       non-zero, the thumb/percentage showed wrong values silently.
;       The fix: save the effective total on the STACK (push ax) before
;       FastMul, pop it into BX after (pop bx). The stack is immune to
;       FastMul's register clobbering. Applied to BOTH DrwBar and DrwSt
;       hex paths. The text-mode path (which loads from memory) was
;       always safe and is now unified with the hex path through the
;       same push/pop sequence.
;  203. DrwBar LABEL AMBIGUITY: the 2.02 hex branch had jbe @@f that
;       resolved to @@hcap (next @@ label) instead of the full-thumb
;       @@f. DrwBar rewritten: hex computes hexRows into AX, falls
;       through to the unified text-mode thumb code. One path.
;  204. DrwSt @@hs RENAMED to @@hshft (latent conflict with Main's
;       @@hs). mul cx replaced with shifts.
;  205. ScrDn HEX CARRY CHECK: jc @@s added after add ax,linesVis.
;  206. MOUSE RELEASE-WAIT: jz → jnz (was inverted).
;
; Revision 2.01 fixes (172-186; the 2.00 audit pass - the 'I' hang, the
; search rewrite, hex-mode navigation and the vaporware purge):
;  172. 'I' (AND 'V') HUNG THE VIEWER: U2A32's divide-by-10 loop tested
;       "quotient == 0" with "or dx,ax" - a DESTRUCTIVE or that left
;       DX = high|low, so the next iteration divided the OR-mangled
;       pair instead of the true quotient: the value never reached 0:0,
;       the loop pushed one "digit" word per iteration and SP marched
;       down through the whole 64 KiB segment, overwriting the program
;       itself with the pushed words (~29.275 iterations on a 24 KiB
;       file) before the CPU went on executing smashed code. Proven by
;       emulation: the very first key that formats a 32-bit number
;       ('I' info, 'V' stats) froze the machine. The test is now
;       "or bx,ax" - BX holds the high quotient and is dead after
;       "mov dx,bx" - so DX:AX survive intact and any 32-bit value
;       converges in at most 10 iterations. One byte in the image.
;  173. THE SEARCH PROMPT PAINTED GARBAGE: PopAsk used SI both as the
;       caller's prompt pointer (uses list) and as the save loop's
;       video cursor; by the time the prompt row was painted SI held
;       popOff+4*rowAdv - an offset into the CODE - and the box showed
;       code bytes instead of "Find:". The prompt pointer is now
;       pushed before the save loop and popped after it.
;  174. THE SEARCH LINE NUMBERS WERE FICTION: DoSearch's scanner
;       counted BX from 0 while the reader was already positioned at
;       the walk's target line, so every match was recorded as a
;       BX-relative "line" - a forward search for a word on every
;       line reported a hit but never moved the view. BX now starts
;       at the scan's true first line (forward: curLine+1; back: 0),
;       forward matches stop at the first hit, and the back scan
;       stops at curLine instead of walking to EOF.
;  175. AN ESC-ABORTED SEARCH CORRUPTED THE VIEW: the abort exit left
;       curPos deep in the scan while curLine stayed put, so the next
;       Down painted lines from the middle of nowhere. All exits now
;       restore the saved curPos through SeekSoft.
;  176. THE POSITIONING WALK AFTER A HIT THREW THE VIEW BACK TO BOF:
;       the second walk left curPos on the found line, then a
;       copy-pasted "curPos=0 / SeekSoft" block re-anchored the reader
;       at the top of the file - the view showed lines 0..22 labelled
;       as the found lines. The block is gone; curPos stays on the
;       hit, and the cold repaint parses exactly the right lines.
;  177. HEX MODE NAVIGATION WAS TEXT MODE'S: Up/PgUp ran ScrUp AND
;       HexUp1 (curLine moved twice, through the TEXT cache), Down
;       was blocked by the totLines limit (a binary with 100 text
;       lines could not scroll past row 77 of its hex view), End
;       jumped by text lines and the scrollbar walked the text
;       scanner. ScrUp/ScrDn are hex-aware now (one row, hex EOF
;       checked against fileSize), End and the scrollbar map hex
;       rows, HexUp1/HexDn1 are gone (movement lives in ScrUp/ScrDn,
;       painting in DrwUp1/DrwDn1), and bookmarks skip the walk in
;       hex mode. Hex mode can show the first 65.536 rows (1 MiB).
;  178. A PRINT ERROR UNANCHORED THE READER: the PRN-error paths
;       returned with the DOS pointer and bBase reset to 0 while
;       curPos still pointed at the view - the next refill read from
;       the top of the file. Every exit of PrintFile now restores
;       curPos through SeekSoft.
;  179. BINARY DETECTION IGNORED HIGH BYTES AND PAID TWO SEEKS: the
;       >7Eh branch fell into "ok" on both paths (a file of pure FFh
;       was "text"), and the probe seeked to BOF twice although Init
;       had just left the fresh reader at BOF. Bytes >= 7Fh now count
;       toward the 5% binary threshold, the two seeks are gone, and
;       the probe leaves the first block buffered for CountLines.
;  180. 'V' SHOWED THE SAME TWO NUMBERS AS 'I': ShowStats now shows
;       lines, bytes AND the file's date/time (INT 21h AX=5700h),
;       using the svDate/svTime/sDate slots that 2.00 declared and
;       never touched.
;  181. 'G' GOES TO A LINE: 2.00's help advertised "Ctrl+Home goto
;       line N" but no handler existed; the AtoU parser and the
;       sAskGoto prompt were dead data. The G key now pops the prompt,
;       parses the number and jumps (clamped to the last top line).
;  182. THE VAPORWARE TOGGLES ARE GONE: 'W' (wrapOn) and Ctrl+K
;       (lnNumOn) toggled flags that nothing ever read, and 13 more
;       dead state/string/data slots (wrapTop, bmWrap, prnOn, nWords,
;       nChars, inWord, nBinBytes, svAttr, infoTab2, iLine2..iLine5,
;       hHexTab, sLines, sWords, sChars, sAttr, sAnyKey, paintRow)
;       shipped bytes for nothing - all removed, ~330 bytes less
;       image, and the help no longer promises features that do not
;       exist. Ctrl+Y / Alt+Y (bookmarks) stay: they work.
;  183. THE THREE vcValid/.if COMPOUND TESTS GO THROUGH A REGISTER:
;       ".if (vcValid && vcTop==curLine+1)" compares two memory
;       operands inside the HLL .if - ASMC 2.40+ accepts it, older
;       ASMC/JWasm builds do not. The explicit "mov ax,vcTop" form
;       assembles everywhere at zero cost.
;  184. HexDraw's "mov al,al" (a copy-paste no-op) is gone.
;  185. POPASK STORED THE COUNTER, NOT THE CHARACTER: the input loop
;       loaded askCnt into AX ("mov ax,word ptr askCnt") BEFORE the
;       "mov [bx],al" store, so the pattern buffer received 00 01 02
;       ... instead of the typed text - every find/scan/goto acted
;       on garbage (a search could never match what was typed). The
;       character now rides in DL across the count compare.
;  186. HEX MODE CRASHED THE VIEWER (ASMC "USES" SEMANTICS): a local
;       subroutine inside a "proc uses" body cannot end in "ret" -
;       the assembler expands EVERY ret of the procedure with the
;       saves' pops, so @@hexb's ret became 7 pops + ret and each of
;       its 36 calls per row ate 7 words of HexDraw's stack: HexDraw
;       returned through a garbage address into the PSP, walked the
;       zeros straight into the entry point and RE-RAN Init - Alt+H
;       and every binary file's auto hex view froze the machine.
;       The nibble painter is now its own proc (HexB, no USES), whose
;       ret is a plain ret.
;  187. POPASK'S RESTORE LOOP BROKE THE CX CONTRACT: AdvRow leaves
;       156-2*BP (76) in CX, and PopAsk returned that instead of the
;       typed count - every "mov srLen,cx" stored garbage. The count
;       is reloaded from askCnt after the loop.
;  188. HEX OFFSETS PAINTED 1F IN THEIR SECOND BYTE: HexDraw loaded
;       AH with ATTR_CONT before saving the offset's low word, so the
;       byte that AH held (offset bits 8-15) was destroyed and every
;       row address read 00001F00-style. The push now comes first.
;  189. THE SEARCH WALK NEVER WALKED: DoSearch read its line count as
;       "mov cx,ax" AFTER "call SeekSoft" - which clobbers AX - so the
;       count was SeekSoft's leftover (0 for any file under 64 KiB):
;       the scan read line 0 while its counter said curLine+1, and
;       every recorded line number was one past the truth. The count
;       is now captured before the call.
;  190. PgDn IN HEX MODE HUNG: ScrDn's hex branch scaled with
;       "mov cx,16 / mul cx", but Main's PgDn holds its loop counter
;       in CX - every ScrDn reset it to 16 and the loop never counted
;       down. The x16 goes through BX now (ScrUp/End/scrollbar keep
;       their contracts).
;  191. WRCNTROW DESTROYED ITS CALLERS' BX SINCE FIX 143 (v1.14): the
;       "push bx" that was supposed to save the slot cursor sat ONE
;       LINE TOO LATE - right after "mov bh,ATTR_CONT" - so it saved
;       the clobbered value and every call returned BX = 1Fxx. The
;       cold-fill slot cursor stuck at a wrong address, the remaining
;       22 rows parsed straight over the program's own state block,
;       and cache-hit paths painted stale slots (the 8086 build got
;       away with it by pure layout luck; the 386 build painted the
;       wrong top row after PgDn+Up). The push now precedes the load.
;  192. THE SEARCH LINE COUNTER LIVED IN BX - WHICH CACHEPOS CLOBBERS:
;       the positioning walk calls CachePos (its cache-slot index is BX)
;       before every RdLine, so the counter survived the walk as garbage
;       and every match landed on a nonsense line. The counter rides in
;       DI now (RdLine/MatchStr/KeyAvail all preserve it).
;  193. Version 2.01; the image stamp is "<4VIEW201>". SMART.INC
;       stays at v2.43.
;
; Revision 1.35 changes (171; the keyboard feels faster):
;  171. KEYBOARD TYPEMATIC SET TO MAXIMUM on AT+ (30 cps, 250 ms delay).
;       The IBM AT BIOS default is ~10 cps with 500 ms delay: a held
;       Down key scrolls only 10 lines/second, and the first auto-
;       repeat does not fire until 500 ms after the press - on a 10.000-
;       line file scrolling to the end takes ~16 seconds of holding.
;       INT 16h AX=0305h BL=00 sets 30 cps with 250 ms: held keys scroll
;       3x faster (30 lines/sec) and the repeat starts in half the time
;       (~8 seconds for the same file). The AT keyboard BIOS (INT 16h
;       AH=03h) is available on AT (286+) and later; PC/XT is detected
;       via INT 15h AH=0C0h (system config: model byte >= 0FDh =
;       PCjr/XT/PC) and left alone. Done restores the IBM AT default
;       (BL=22h: 500 ms, ~10 cps). ~30 bytes, both builds; the INT 16h
;       call is a safe no-op on machines without the AT keyboard BIOS.
;       Version 1.35; the image stamp is "<4VIEW200>". SMART.INC stays
;       at v2.43.
;
; Revision 1.34 changes (168-170; the ESC-abort fix, the 386 U2A and the
; running line count - a review pass found three improvements):
;  168. ESC NOW REALLY ABORTS THE LOAD (fix 162 was dead code). FillBuf's
;       peek of the BIOS keyboard ring read the keystroke word from
;       0:[bx+0040h] - but bx holds the ring HEAD VALUE (an offset into
;       segment 0040h, typically 001Eh..003Ch), and the linear address
;       of 0040:[head] is 0:0400h+head, NOT 0:0040h+head. The code read
;       0:005Eh..0:007Ch (random low memory) instead of 0:041Eh..0:043Ch
;       (the keyboard ring): the value was never 011Bh, so the ESC was
;       never detected and the load could not be interrupted. One byte:
;       [bx+0040h] -> [bx+0400h]. The fix 151 comment that originated the
;       error ("a DS=0 form would need [bx+0040h]") is also corrected.
;       Verified: a pending ESC now makes FillBuf return 0, RdLine unwinds
;       through its EOF exit, CountLines closes with the lines counted so
;       far and Main's .case 01h picks up the untouched ESC and quits
;       through Done.
;  169. THE 386 BUILD'S U2A USES NATIVE DIV. The fix 13 shift chain
;       (division by 10 via shifts and adds) wins on an 8086 (DIV r/m16
;       costs 144-162 cycles, SHL ~2), but on a 386 DIV r/m16 drops to
;       14-22 cycles and the balance flips: the chain's 10+ shifts and
;       the .while correction loop cost more. The 386 path is now five
;       DIV bx (one per digit); the 8086 path keeps the shift chain
;       untouched. Same output contract (digits pushed AH=0, fix 148).
;       U2A is called 2-3 times per DrwSt and once per ShowProg block
;       (fix 170), so the gain is small in absolute terms but the code
;       is simpler and the 386 target stops paying the 8086 tax.
;  170. THE RUNNING LINE COUNT IS SHOWN DURING THE LOAD. The status bar
;       showed "Loading <path>..." with blinking dots and a 20-cell bar;
;       on a big file the bar repaints only 12 times per 385 KB and a
;       30 MB file that saturates at line 65.535 leaves the bar stuck at
;       2 cells for the whole load - the only sign of life was the
;       blinking dots. ShowProg now paints "L:NNNNN" (right-aligned,
;       columns 50..56) next to the bar on every 32 KiB block: the
;       growing line count is immediately visible. StatLoad's name clamp
;       shrinks 54 -> 46 to make room; U2A writes to a 16-byte scratch
;       at stBuf+80 (StatLoad uses 0..49, DrwSt 0..64, so 80..95 is
;       free). ~30 bytes + ~200 cycles per block, both builds.
;       Version 1.34; the image stamp is "<4VIEW34>". SMART.INC stays
;       at v2.43.
;
; Revision 1.33 fixes (167; the 100% state no longer wrecks the screen):
;  167. THE BAR'S LAST REFILLS WIPED THE SCREEN AND FROZE THE VIEWER:
;       fix 166's pos clamp DESTROYED the copy it was about to shift:
;       "sub ax,progSize / sbb dx,progSize+2 / jb @@posok" left DX:AX
;       holding the WRAPPED DIFFERENCE (curPos-progSize) on the keep
;       path - the branch every honest refill takes, since curPos <
;       progSize mid-file - and the normalization shift then scaled
;       THAT. The quotient climbed past 20 as curPos neared the end
;       (measured on the real 386 COM: 21 cells at 98.4% of a 30 MB
;       file), "mov cx,20 / sub cx,si" wrapped to 0FFFFh and the
;       empty-rail REP STOSW swept 131 KB across the video segment
;       (B800:0FA0 forward, wrapping twice): the whole screen became
;       the A_STAT mid-shade dither - the reported uniform teal - with
;       only the just-painted filled cells surviving as the black block
;       at columns 59-78 of the status row. The last ~130 refills kept
;       repainting the same wreck (the load's tail reads as a hang at
;       3300 cycles/ms) and the header row, never repainted after
;       Init, stayed wiped for good. The clamp now runs AFTER the
;       shift, where one unsigned 16-bit compare does it: pos16 =
;       curPos>>SI is clamped against BX = progSize>>SI (min(a,b)>>s =
;       min(a>>s,b>>s), so the quotient is untouched for pos <= size
;       and exactly 20 past it; curPos itself stays read-only).
;       THE ESTIMATOR'S DIV GUARD WAS ALSO INVERTED (166): "jb @@avok"
;       jumped to the saturated path when DX < CX - the one case where
;       the division is SAFE - and fell into the DIV when DX >= CX,
;       the exact #DE case. For every real file the average was forced
;       to 0FFFFh, the estimate stayed above progSize and the 166
;       rescale never engaged at all (files whose lines average 64 KB+
;       took the #DE instead). jae restores the intent: the running
;       average divides while it fits a 16-bit quotient and saturates
;       only when it would not. Verified by the Unicorn emulation of
;       the real 386 COM - the 30 MB non-saturating file that wiped at
;       98.4% now sweeps 0..20 with the screen intact; the 30 MB
;       saturating file finally gets the rescaled denominator (progSize
;       shrinks to 65.535*avg once totLines hits 256) and its bar
;       spans the ~4.2 MB the scan really reads; the 72 KB-line file
;       divides without #DE; 300 KB and 200 KB regressions stay clean -
;       plus the listing diff of both COMs. Version 1.33. SMART.INC
;       stays at v2.43.
;
; Revision 1.32 fixes (166; the bar spans the scan's REAL work):
;  166. THE BAR CRAWLED, THEN JUMPED: with the 65.535-line saturation
;       (fix 10) a 30 MB text file's scan covers only ~13% of the
;       bytes, so the byte-based bar could reach just 2 of its 20
;       cells before the load ended - the fix-165 beat made the final
;       20/20 state visible, but the 2-to-20 jump stayed abrupt ("it
;       fills one cell, fills the other, then all of them"). The bar's
;       DENOMINATOR now rescales: once totLines crosses EST_AT (256)
;       lines, the running average (curPos/totLines, 32/16 DIV with a
;       #DE guard) estimates where the saturation will stop the scan
;       (est = 65.535 * avg, one 16x16 MUL) and progSize SHRINKS to
;       it - min(est, progSize), so the bar can only speed up, never
;       jump back. The sweep then spans the ~4 MB the load really
;       reads and completes at 20/20 without a jump. When the scan
;       outgrows the estimate (heterogeneous line lengths), curPos is
;       clamped to progSize BEFORE the normalization shift - a
;       register copy, curPos stays read-only - so the quotient stays
;       exact (<= 20) instead of wrapping out of the 16-bit window.
;       One shot per load (estDone), invisible at the trigger (both
;       denominators still paint ~0 cells there), free in STDIN mode
;       (progSize = 0 exits before it), and it composes with the 165
;       beat: an estimate miss that still stalls the bar below 15
;       cells keeps its completion hold. ~55 bytes + 1 data byte; the
;       per-refill cost is one byte test (estDone). Verified by the
;       refill-by-refill bar timeline for 5 line lengths (the jump is
;       gone: in every stationary case the last refills paint 19-20
;       cells), a 100.000-case random quotient sweep with the clamp
;       (always 0..20, no #DE, no MUL overflow), the 64 KB-line guard
;       case (DX >= CX) and the listing diff of both COMs. Version
;       1.32. SMART.INC stays at v2.43.
;
; Revision 1.31 fixes (165; the completion hold actually fires):
;  165. THE FIX-164 HOLD WAS DEAD CODE: its condition read barCells
;       AFTER the final paint - which had just overwritten the last
;       refill's count with exactly 20 - so "below 15" was never true
;       and the hold never ran: the bar still vanished from its last
;       sweep value (2 cells on the reported 30 MB file), 1.30 behaved
;       exactly like 1.29. The count is now SNAPPED into BL before the
;       final ShowProg (whose uses-list keeps BL alive across the
;       call) and the hold tests the snapshot: it fires exactly when
;       the sweep stopped below 15 cells. The beat is widened to 8
;       ticks (~440 ms) so the jump to the full bar is unambiguous.
;       Verified by an instruction-faithful trace of both tails (the
;       1.30 order holds 0 of the 6 traced scenarios - the proof of
;       the bug - the 1.31 order holds exactly the sub-75% ones), by
;       the re-run of the 1..4 GiB-1 quotient sweep (final paint =
;       exactly 20, no MUL overflow, no #DE) and by the listing diff
;       of both COM images. Version 1.31. SMART.INC stays at v2.43.
;
; Revision 1.30 fixes (164; the completed bar becomes perceptible):
;  164. THE COMPLETED BAR WAS INVISIBLE: fix 163 painted the final
;       20/20 cells, but that paint lasted only the microseconds DrwSt
;       needs to reach the status repaint - on the saturating case
;       (fix 10's 65.535-line early exit stops a 30 MB text scan ~13%
;       in, so the bar's honest sweep ends at 2 cells) the bar seemed
;       to vanish from 2 cells, "as if the load never finished". The
;       completion now gets a hold: ShowProg leaves its filled-cell
;       count in barCells, and CountLines - right after the final
;       paint - freezes ~6 BIOS ticks (~330 ms) when the last refill's
;       bar sat below 15 cells (75%): the jump to the full bar is the
;       visible "load done" beat exactly where the sweep stopped far
;       from it. Loads whose sweep reached 19-20 cells (any file over
;       ~640 KB) keep ending at full speed: the near-full bar was
;       already on screen for the whole last 32 KiB block. An ESC-
;       aborted scan holds too - the beat delays Done by ~330 ms,
;       harmless. The wait polls the BIOS tick word at 0:046Ch for 6
;       EDGES (wrap-safe, no DOS call; AX/SI are dead there), ~30
;       bytes both builds. Version 1.30. SMART.INC stays at v2.43.
;
; Revision 1.29 fixes (163; the load bar completes its sweep):
;  163. THE PROGRESS BAR NEVER PAINTED 100%: ShowProg repaints at every
;       FillBuf refill from curPos, but curPos is materialized ONCE PER
;       LINE (RdLine's @@dones), so the last paint always ran behind the
;       reads - and CountLines retired progSize without painting again.
;       Two freezes, both hit by a 30 MB text file:
;       - the scan SATURATES at line 65.535 (fix 10) and breaks out
;         MID-FILE: 65.535 lines of ~60 bytes is ~4 MB, so the bar froze
;         at ~13% of 20 cells and the load ended right there;
;       - a file whose last line lacks the trailing CRLF hits the EOF
;         refill mid-line, whose paint ran with the STALE line-start
;         curPos (~95%): only files ending in CRLF flashed 100%, by
;         luck of their refill falling between lines.
;       The fix is five instructions in CountLines: after the scan loop
;       curPos is forced to progSize and ShowProg runs ONE more time -
;       the quotient is exactly 20/20 cells whether the scan reached
;       the EOF or saturated mid-file; progSize is retired right after
;       and the existing curPos=0 reset follows, so nothing else moves.
;       An ESC-aborted scan flashes its forced 100% for the few
;       instructions before Done restores the screen. ~100 cycles once
;       per load, both builds.
;       Version 1.29. SMART.INC stays at v2.43.
;
; Revision 1.28 fixes (160-162; the follow-up performance pass - real
; and perceived. A full re-read of the 1.27 source; both builds
; re-assembled with ASMC and the COM images diffed against 1.27: the
; only diffs are the intended instructions, the version digits and
; the @Time stamp of the About box. The scanner state machine is
; untouched, so the fix-155 simulator (scripts/sim_store386_127.py)
; stays authoritative for the store/consume semantics):
;  160. THE -3 SCANNERS AND PAINT LOOPS STOP PAYING THE MICROCODED
;       STRING-OP TOLL: on a 386 LODSD costs ~12 cycles and STOSD ~11
;       (LODSB/STOSB the same) while MOV EAX,[SI] is 4 and MOV [DI],r
;       is 4 - the single (non-REP) string forms only pay off when REP
;       amortizes them, and none of these sites is REP. The four hot
;       sites move to MOV + pointer-add, 8086 code untouched:
;       - the count scan's LODSD (fix 79) becomes MOV EAX,[SI]/ADD
;         SI,4: ~1.5 cycles/byte less on the ~7.5 of the pre-scan that
;         IS the load pass (~20% off it);
;       - the store scan's LODSD + "mov eax,ebp"/STOSD (fixes 80/142)
;         become MOV EAX,[SI]/ADD SI,4 and MOV [DI],EBP/ADD DI,4: ~13
;         cycles less per stored dword on the parse PgDn/PgUp pay 23
;         times per page (the fix 142 park stays - the dword now
;         stores straight from EBP, the EAX feed is gone);
;       - the candidate re-scan tails (@@sr/@@dr) swap LODSB/STOSB for
;         MOV/INC: 6+6 instead of 12+11 per re-scanned byte (the
;         TAB-heavy lines);
;       - WrCntRow's two pair loops swap LODSW (12->6) and both STOSW
;         (11->5+2, ES override) on -3: ~14 cycles less per pair on
;         every painted row.
;  161. THE 8086 PAIR LOADS GO THROUGH MOV: LODSW is 16 cycles on an
;       8086, MOV AX,[SI] is 10 (8+EA 2) and ADD SI,2 is 4 - 2 cycles
;       less per pair. Applied to the four LODSW of the count scan's
;       8-byte unroll (the load pass: ~1 cycle/byte off the ~22 of fix
;       67), the store scanner's pair loop (fix 60's ~44.5/byte path;
;       the STOSB stores STAY: 11 beats MOV [DI],AL+INC DI 16, fix
;       60's own measurement) and WrCntRow's pair loops (shared code,
;       both builds win). The candidate contract is untouched: MOV
;       AX,[SI] leaves AL/AH and SI exactly where LODSW did (the @@c1
;       handler still finds P2 in AH, fix 141). The byte tails keep
;       LODSB everywhere: 12 beats 10+3 there.
;  162. ESC INTERRUPTS THE LOAD: the pre-scan is the one stretch where
;       4VIEW ignores the keyboard (an 8088 needs ~1.8 s for 385 KB;
;       fixes 70/86/156 made the wait visible and painted the first
;       view early, but ESC stayed queued until the WHOLE scan ended).
;       FillBuf now peeks the BIOS ring once per 32 KiB refill (zero
;       per-line cost) and, ONLY while the load pass runs (progSize
;       != 0 - fix 86's exact lifetime), a PENDING ESC - never
;       consumed - makes the refill report 0 bytes: RdLine unwinds
;       through its normal EOF exit, CountLines closes with the lines
;       counted so far, the first Draw paints the captured view and
;       Main's loop finds the untouched ESC and quits through the
;       normal path (Done restores the screen). The fake EOF is
;       unobservable: nothing can rely on the truncated totLines
;       before the queued ESC quits, a typed-ahead non-ESC key keeps
;       waiting, and the viewing refills (GoLine, cold fills, the
;       ScrUp rescan) are gated out by the progSize test. ~45 bytes
;       and ~100 cycles per block on both builds.
;       Version 1.28; the image stamp is "<4VIEW28>". SMART.INC stays
;       at v2.43.
;
; Revision 1.27 fixes (155-159; a full read of the 1.26 source plus a
; source-level Python re-simulation of the 386 store scanner over
; block-straddling corpora - scripts/sim_store386_127.py, the same
; method the 1.24 pass used; both builds re-assembled with ASMC and
; the changed sites diffed against the 1.26 images):
;  155. THE -3 BUILD TRUNCATED EVERY DISPLAY LINE CROSSING A 32 KiB
;       BLOCK EDGE (fix 142 regression). The store scanner's SWAR
;       rounds park the clean dword in EBP ("mov ebp,eax"), and BP
;       doubles as RdLine's store/consume flag - tested once per line
;       at @@fx. Fix 142's comment claimed "BP is read only at the @@fx
;       entry", but @@fx IS re-entered after every refill (fix 121:
;       @@rfin jumps there): a round that ends exactly at the block end
;       takes @@sloop's "jz @@refill" with BP = the last dword, FillBuf
;       reloads the block, and @@fx's "or bp,bp" then tests the dword's
;       LOW word - nonzero for any ASCII pair - and switches the REST
;       of the line to CONSUME mode: nothing more is stored, the slot's
;       length byte counts only the stored part and WrCntRow paints the
;       line cut at the 32 KiB multiple (curPos/vPos stay exact: the
;       consume scan still walks to the true EOL, only the text is
;       lost). Reachable from DrwCnt's and DrwDn1's cold fills, DrwUp1
;       and the ScrUp rescan - i.e. every PgDn/PgUp beyond the cache
;       and every Up across a boundary on the -3 build. The 8086 build
;       never touches BP in its store rounds and was always right (as
;       was the -3 count scan: @@fw/@@fwn use EAX/EDX only, so the load
;       pass never showed it). The store scanner's flag is logically 0
;       by construction (only @@sful can set it to 1, and it runs
;       BEFORE any round), so the round end restores it: "xor bp,bp"
;       after @@swn's DEC/JNZ, 2 bytes on -3, ~2 cycles per round
;       (a round is hundreds of bytes), and the refill continuation
;       keeps its mode for ANY line/block layout. The simulator
;       reproduces the truncation on 1.26's algorithm and 0 mismatches
;       with the fix over every corpus.
;  156. VIEW #1 IS PAINTED THE MOMENT IT IS CAPTURED (the reported
;       "dibuja la primera pantalla en cuanto este cargada"): CountLines
;       already parsed lines 0..22 in store mode into their vCache
;       slots (fixes 55/85), but the first paint waited for the WHOLE
;       pre-scan - a big file showed only the chrome, "Loading ..."
;       and the progress bar for the entire scan (~1.8 s per 385 KB on
;       an 8088@4.77, versus ~35 ms to parse 23 lines and paint them).
;       The capture-complete branch now calls RingPaint ONCE - the
;       totLines==LINES_VIS-1 test fires exactly once per file, the
;       slots and vPos entries are already consistent, curLine=0,
;       ringN=23 - and the pre-scan continues in count mode with the
;       bar repainting per block (FillBuf/ShowProg). RingPaint DIRECTLY,
;       NOT Draw/DrwCnt: mid-scan curPos is the start of line 23, NOT
;       of line 0, so DrwCnt's cold path would parse the WRONG 23 lines
;       into the slots and corrupt the capture; DrwBar would read
;       totLines=22 and paint a full thumb contradicting the bar; and
;       DrwSt would wipe the "Loading ..." text and the bar cells.
;       RingPaint touches rows 1..23 only: the status row keeps the
;       loading text, the blinking dots and the bar, the scrollbar stays
;       rail-only (honest: the size is not known yet) and the first
;       real Draw after the scan repaints everything with the true
;       numbers. STDIN keeps its FillStdin+Draw flow: a pipe may stall
;       mid-fill, and its first screen IS the first 23 lines.
;  157. RINGPAINT'S WRAP LIMIT VIA THE AH TRICK on the 8086: "mov
;       ax,ringN / shl ax,8" expanded to EIGHT 1-bit shifts (fix 95
;       hoisted the computation out of the row loop, but the chain
;       stayed). "mov ah,byte ptr ringN / xor al,al" is 2 instructions
;       for any ringN < 256 - the same addressing SLOTPTR uses; the -3
;       build keeps its single native "shl ax,8". ~16 bytes and ~16
;       cycles less per repaint on an 8086, zero change on -3.
;  158. RDLINE'S ENTRY NUL STORE IS DEAD: "mov byte ptr [di],0" ran
;       before the scanners, but RdLine has ONE exit (@@ret0) and the
;       shared @@dones epilogue ALWAYS writes the NUL at [di] and the
;       length byte before it - no path reads wDest mid-call. 3 bytes
;       and ~14 cycles per line off the load pass; the fix 97
;       write-before-read audit for lBuf now rests on the exit alone
;       (still before any paint).
;  159. DRWBAR'S "jz @@d" AFTER "sub bx,LINES_VIS" IS UNREACHABLE: the
;       thumb section only runs for totLines >= 24 (the "jbe @@f" above
;       routed totLines <= 23 to the full-thumb path), so bx =
;       totLines-23 >= 1 and the zero test never fired. 2 bytes less
;       (the same dead-code class as fix 147). Version 1.27; the image
;       stamp is "<4VIEW27>". SMART.INC stays at v2.43.
;
; Revision 1.26 fixes (152-154; the 1.25 audit - full read of the source
; plus a numeric re-verification of the arithmetic blocks: U2A over the
; whole 16-bit range, FastIMul for every constant -32768..65535 and
; FastMul for the factors this code uses, both against a 32-bit
; reference, zero failures; SMART.INC needs no change):
;  152. FULLPATH'S LENGTH CLAMP WAS INVERTED: the "ja @@okl" aimed the
;       65..128-char Truename results AT the copy (fName holds 65 bytes:
;       CX up to 128 overran it into lBuf, and DrwHdr's "mov cx,160 /
;       sub cx,di" row pad went NEGATIVE - shr cx,1 turned 0FF86h into
;       ~32.700 words and the rep stosw swept the whole video segment
;       the moment Init repainted the title after FullPath, both builds),
;       while the 0..64-char paths were force-clamped UP to a fixed
;       64-byte copy that only worked thanks to the embedded NUL. The
;       jump now goes to @@keep: a path that does not fit keeps the name
;       as typed (the documented behavior since 1.01), anything else
;       copies its own length. 3 bytes less, and the fName/title/
;       StatLoad layout contract holds by construction again.
;  153. THE TWO SLOT-WRAP TESTS ARE UNSIGNED BY OPCODE: the ".if (bx >=
;       offset vCache+LINES_VIS*SLOTSZ)" of DrwDn1's cold fill and
;       DrwCnt's repaint only compared unsigned because 0CA07h does not
;       fit SWORD (fix 149's exception to the signed-.if rule); explicit
;       cmp/jb keeps the branch unsigned for ANY image layout at an
;       identical byte count, joining the discipline of fixes 93/129/140.
;  154. BLKCP'S EVEN-COUNT CONTRACT DOCUMENTED (zero code change): the
;       copy runs MOVSW/MOVSD, so an odd CX would silently drop the tail
;       byte; every call site passes an even count (4000 for the page
;       save/restore, the popup rows, ringN*256 for the view buffer) and
;       CpyN serves any-count copies. Version 1.26; the image stamp is
;       "<4VIEW26>". SMART.INC stays at v2.43.
;
; Revision 1.25 changes (151; the idle key poll - the hottest loop of the
; program, ~1900 passes per keypress (fix 81) - verified by assembling
; both builds with ASMC and diffing the COM images: the only diffs are
; the intended bytes below):
;  151. KEYAVAIL SETS DS=0, NOT DS=0040h: the poll loaded the BIOS data
;       segment with "mov ax,0040h / mov ds,ax" (5 bytes, 4+2 cycles on
;       an 8086) although the ring head/tail words live just as well at
;       LINEAR 0:0041Ah/0:0041Ch: "xor ax,ax / mov ds,ax" is 4 bytes and
;       3+2 cycles, and the direct displacements only gain the segment
;       nibble (A1 1A 00 -> A1 1A 04, 3B 06 1C 00 -> 3B 06 1C 04) at
;       zero byte cost. 1 byte and 1 cycle less per expansion, 3
;       expansions per poll loop set (Main idle, End drain, mouse drag):
;       3 bytes per build, ~1900 cycles per keypress on an 8088, and the
;       386 build keeps its cycles (xor == mov imm there). ReadKey KEEPS
;       DS=0040h (fix 25): it dereferences the head VALUE in BX
;       ("mov ax,[bx]"), and a DS=0 form would need [bx+0400h] (the linear
;       base of segment 0040h is 0400h, not 0040h - fix 168) - 8B 87 00 04
;       vs 8B 07: 1 byte MORE and 4 cycles more on an 8086, net worse
;       in both builds. The image stamp moves to "<4VIEW25>".
;
; Revision 1.24 fixes (141-150; a full read of the 1.23 source against the
; machine simulation: every change was first proven equivalent by the
; scripts/sim_rdline_124.py and sim_wrcntrow_124.py models - block sizes
; 8, 16 and 32 to stress every block edge - and then checked at the BYTE
; level by assembling both builds with ASMC and diffing the COM images:
; the only diffs are the intended instructions below):
;  141. RDLINE'S @@c1 RE-READS [si-1] FOR NOTHING: the store scanner's P1-CR
;       handler tested the CRLF partner with "cmp byte ptr [si-1],10" - a
;       memory EA + read (~13-17 cycles on an 8086) - although the partner
;       is ALREADY LOADED in AH: @@c1 is reached only from @@sp, one
;       instruction after the LODSW that put P2 in AH (fix 54's own comment
;       says "the partner is the ALREADY LOADED AH"; the 1.23 code
;       contradicted it). "cmp ah,10" is behaviorally identical - proven by
;       the simulator, which asserts AH == [si-1] at every @@c1 - and 1 byte
;       less: ~13 cycles saved per CRLF line ending at an ODD slot of the
;       display parse, the most common line ending of DOS text. The runtime
;       assertion is dropped in 1.24: the single-line code cannot diverge.
;  142. THE 386 STORE SCANNER KEEPS THE DWORD IN EBP: after the SWAR test
;       said "no candidate", the clean dword was re-read from memory
;       ("mov eax,[si-4]" = 66 8B 44 FC: MOV r,m costs 4 cycles on a 386
;       against 2 for MOV r,r, plus a bus read racing the prefetch queue)
;       although LODSD had just fetched it. EBP is DEAD inside the scanner body
;       (BP's store/consume flag is read only at the @@fx entry - @@full,
;       reached from @@sful, never tests it), so "mov ebp,eax" parks the
;       dword in the register and "mov eax,ebp" feeds the STOSD: one bus
;       read less per stored dword on the parse that PgDn/PgUp pay 23
;       times per page. RdLine's uses list already restores BP. The
;       simulator runs the reload and the EBP forms through the same
;       corpora with identical output.
;  143. WRCNTROW'S PAIR LOOPS READ ONE LODSW PER TWO CELLS: the old pair
;       tested and stored each byte separately (11 instructions, ~73
;       cycles per pair on an 8086: LODSW + 4 CMP/Jcc + 2 STOSB + MOV +
;       LOOP). Both loops now build the two cells from ONE LODSW - BH
;       carries ATTR_CONT, "mov bl,ah" saves the second char and "mov
;       ah,bh" joins the attribute to the first: 6 instructions, ~63
;       cycles per pair (8086) and ~25% less on the -3 build. BX is the
;       callers' slot cursor (DrwCnt walks the view with it), so one
;       PUSH BX/POP BX pair guards the paint section - the documented
;       "clobbers AX CX SI DI only" contract is unchanged, and DX/BP
;       (RingPaint's wrap limit, DrwCnt's vPos cursor and row base) are
;       never touched. The 77-cell output is identical for every
;       (len, hPos, content) combination: sim_wrcntrow_124.py runs the
;       226.950-case matrix of both loops, 0 differences.
;  144. RDLINE'S @@refill WRITES A DEAD bIdx: "mov ax,si / sub ax,offset
;       bBuf / mov bIdx,ax" is 8 bytes that FillBuf always overwrites
;       ("mov bIdx,0" is unconditional in FillBuf) and that no continuation
;       reads: the EOF exit jumps to @@dones with bIdx=0 (correct - curPos
;       = the new bBase = EOF) and @@rfin recomputes everything from SI.
;       8 bytes and ~9 cycles per 32 KiB block removed.
;  145. THE ORPHAN @@eof LABEL IS GONE: nothing jumps to it since fix 107
;       routed the refill EOF through "xor dx,dx / jmp @@dones" (the label
;       only documented a path that no longer exists); @@donef falls
;       through to @@dones exactly as before. The fix 107 note lives at
;       the branch that forces DX.
;  146. COUNTLINES RESETS wDest ONLY WHEN IT MATTERS: the "mov
;       wDest,offset lBuf" after each captured line ran for lines 0..21
;       although the next capture re-arms wDest to its slot and RdLine
;       only needs a real wDest from line 23 on (count mode's @@dones
;       writes the NUL and the length byte there). The reset moved below
;       the == LINES_VIS-1 test: 6 bytes of code saved, 3 bytes of runtime
;       per captured line, behavior identical (the capture path re-arms
;       wDest before every stored RdLine).
;  147. MOUSEPOLL'S totLines CLAMP IS UNREACHABLE: row <= 22 puts the
;       clicked line at row*(tot-23)/22 <= tot-23, and tot-23 < totLines
;       always (tot > LINES_VIS is guaranteed by the jbe above) - the
;       "cmp ax,totLines / jb @@clp / mov ax,totLines / dec ax" never
;       fires (proven by brute force over tot 24..65535 x row 0..22:
;       0 cases reach the clamp, minimum margin 65534). The 4 bytes are
;       gone and the STRONGER invariant curLine <= totLines-23 - which
;       DrwBar's DIV and DrwSt's percent rely on - is what the code now
;       keeps.
;  148. U2A POPS THE DIGIT INTO AX: the digits are pushed with AH=0 (the
;       corrected remainder is < 10), so "pop ax / add al,'0' / stosb"
;       replaces "pop dx / add dl,'0' / mov al,dl / stosb": 2 bytes and
;       2 cycles less per digit, verified over all 65536 values against
;       the decimal reference (scripts/verify_u2a_clamp.py - the 1.23
;       algorithm is already exact for the whole 16-bit range).
;  149. VERIFICATION NOTE - THE .if SIGNEDNESS SCARE OF THE FIX 148 DRAFT:
;       the two "bx >= offset vCache+LINES_VIS*SLOTSZ" slot-wrap tests
;       were flagged as SIGNED-overflow risks (an image past 8000h would
;       flip the compare), but the ASMC listing of the 1.23 build shows
;       the emitted branch is ALREADY "jb" (unsigned): the constant
;       0CA07h does not fit SWORD, so ASMC classifies the compare as
;       unsigned, and with the threshold below 8000h every BX it can
;       reach is positive too - correct for ANY image layout. No byte is
;       changed; the finding retires the draft fix and documents the one
;       exception to the blanket "ASMC's .if is SIGNED" rule of fixes
;       93/129/140 (immediates above 7FFFh compare unsigned).
;  150. Version 1.24; the image stamp is "<4VIEW24>". SMART.INC stays at
;       v2.43 (audited as part of this pass: the FastMul 386 paths, the
;       shift macro bodies and the FastIMul chain are correct, and the
;       macros 4VIEW does not use cost nothing in the image).
;
; Revision 1.23 fixes (139-140; found with a byte-faithful 8086/386+DOS
; machine simulation running the FULL program twice per session and
; comparing the instruction streams, the DOS calls and the VIDEO PAGE
; between the two runs):
;  139. THE REPORTED LOAD HANG - "SE CUELGAN CARGANDO EL ARCHIVO" ON THE
;       SECOND LAUNCH, BOTH BUILDS. Fix 70's blink repaint of the loading
;       dots pushed the ABSOLUTE di (stBuf+offset) as if it were the
;       OFFSET, then added stBuf again: SI = 2*stBuf+dots landed INSIDE
;       bBuf, and DI = 24*160+2 + 2*(stBuf+dots) painted far past the
;       visible page. The .while (byte ptr [si]) therefore scanned the
;       buffered FILE BLOCK instead of the three dots - and the stosw of
;       every iteration wrote file characters (blink attribute) into the
;       video page, wrapping over ALL 25 rows on every 4 KiB pass. On the
;       FIRST launch the freshly allocated arena is zeroed, so the scan
;       exits after zero iterations and the load looks perfect; DOS gives
;       the SECOND launch the SAME memory block the first run released
;       WITHOUT zeroing it, bBuf still holds the previous run's file
;       bytes (a text file has no 00h), and the scan walks ~33 KB of RAM
;       (it stops on vCache, which Init clears) while sweeping the whole
;       screen with garbage for the ENTIRE load: the user sees a screen
;       full of blinking junk with the status text erased and reads it as
;       a hang. Both builds share StatLoad, hence both hang; the same
;       file matters only because it fills bBuf in run 1. THE FIX: push
;       the real OFFSET (sub ax,offset stBuf before the push), take SI
;       = stBuf+AX and DI = 24*160+2+2*AX. Same instruction count, the
;       dots finally blink WHERE fix 70 wanted them (visible now), and
;       the sweep is gone. Verified in the simulator: the second run's
;       video page during the load is byte-identical to the first's.
;  140. FullPath's length clamp joins fix 93's unsigned discipline:
;       .if (cx>64) is ASMC SIGNED; the Truename length is 0..128 so it
;       could never trigger the signed failure mode, but cmp/ja makes
;       the intent explicit at zero byte cost.
;
; Revision 1.22 fixes (133-138, the maximum-performance pass over the
; 1.21 source; see the full narratives at the end of this header):
;  133. The 386 SWAR zero test computes its tail with LEA+NOT instead
;       of MOV+SUB+NOT: EDX takes cand-01010101h while EAX KEEPS cand,
;       so the NOT eats the copy move and (cand-1)&~cand costs 3 ops
;       instead of 4; TEST doubles as the final mask (EAX is dead past
;       the branch). One op less per dword in BOTH 386 scanners.
;  134. LOOP is 11 cycles taken on a 386 while DEC+JNZ is 9 (and LOOP
;       stays the slow way on every later CPU); every loop the -3
;       build executes (both scanner tails, WrCntRow's two paint
;       loops, the @@t4b byte tail) is DEC/JNZ on -3 now. The 8086
;       build keeps LOOP everywhere - there LOOP (17) beats DEC+JNZ
;       (3+16) and fix 67's unroll-8 already halved its toll.
;  135. The consume re-scan tails (@@dr, @@t4b, BOTH builds) tested
;       AL twice: the JA branch preserves the CMP flags, so the second
;       "cmp al,3" before the JE was dead code - 2 bytes and 2 cycles
;       per re-scanned byte, gone.
;  136. RdLine's thirteen duplicated line-exit stubs (mov dx,1 / jmp
;       or dec si|inc si + mov dx,1 / jmp, three variants x four to
;       five copies) collapsed into the canonical @@lfx / @@decf /
;       @@cr4e / @@crd2: about 40 bytes less and one shared contract
;       ("what SI/DX state does each exit leave") stated once. The
;       hot exits stay zero-extra-hop: count-mode CRLF ends via
;       @@cr4e and LF via @@lfx directly.
;  137. The fix 131 CPU guard ends with JNZ over the fail path instead
;       of JZ + an explicit JMP (3 bytes less, same behavior).
;  138. Version 1.22; the image stamp is "<4VIEW22>". SMART.INC stays
;       at v2.43. A 2x SWAR unroll was modeled and REJECTED: the
;       pair-count accounting breaks under candidate parity shifts
;       (a whole-pair rescan fixes slot A but conflicts with the odd
;       dword peel's continuation), and ~110 bytes for ~7% did not
;       beat fixes 133+134, which deliver most of the win at ~zero
;       cost.
;
; Revision 1.21 fixes (129-132; see the full narratives at the end of
; this header, in the "Revision 1.21 fixes" block):
;  129. GetByte tested bIdx against bLen with ASMC's SIGNED .if - fix
;       118's BUFSZ=8000h makes a full block's bLen read as -32768, so
;       every mid-block peek of the unget path "refilled" 32 KiB early
;       and skipped the block: a CR at the last byte of a full block
;       loaded as garbage (proven by simulation: 2 lines instead of 7
;       on a 200 KB corpus). Now an unsigned cmp/jb, like fix 93 taught
;       everywhere else.
;  130. Fix 127's "exact at the block edge" claim was wrong: @@crhi's
;       GetByte advances bIdx PAST the ungot byte, so curPos = P+1 with
;       the ungot byte at P - every observer (vPos, CachePos, SeekSoft)
;       rode 1 byte late and a SeekSoft dropped the next line's first
;       character. @@dones now subtracts the pending unget (DEC never
;       touches CF, so the ADC into curPos+2 is unaffected; bIdx >= 1
;       whenever hFull is set, so the DEC cannot borrow).
;  131. THE 386 BUILD FROZE PRE-386 MACHINES AT STARTUP: the first
;       386-only instruction (Init's BLKFIL/BLKCP pop eax/movzx ecx)
;       derails any 8086/186/286 the moment Init starts - on an 8086
;       0Fh decodes as POP CS and the machine freezes with the screen
;       half-painted, exactly "la 386 se cuelga al arrancar", while the
;       8086 build runs everywhere (the same mismatch class as fix
;       105). A pushf/popf probe (pure 8086 instructions, ~20 cycles
;       once) now checks the CPU BEFORE any 386 instruction executes
;       and exits with "requires a 386" instead of freezing. Every
;       -3 startup path (BLKCP/BLKFIL/CpyN, both SWAR scanners, FastMul,
;       the block-edge unget/refill engine) was re-verified by a
;       byte-faithful machine simulation over the edge-case corpora:
;       no in-code infinite loop exists on -3; the freeze reproduced
;       only on a pre-386 CPU.
;
; Revision 1.20 fixes (the simplification/optimization pass over the 1.19
; source; see fixes 117-126 at the end of this header): Seek folds into
; SeekSoft and preserves CX, BUFSZ doubles to 32 KiB (free in the file
; since fix 115), Init clears only the view slots the mode uses, WrCntRow's
; paint loop unrolls by two, RdLine's refill shares the fresh-block
; recompute with the entry, DrwUp1's slot wrap is dec/jns, ParseCmd's two
; name loops merge into one, and the curPos save/restore sites use the
; SAVEPOS/RESTPOS macros (zero code change). The battery also caught a
; pre-existing 8086 bug: the consume scanner's CR-at-P2 case peeked
; through GetByte mid-block, leaving curPos 1 byte late (fix 127), and
; KeyAvail became a plain macro (the ASMC-only .INLINE PROTO form is
; gone, byte-identical binaries, fix 128).
;
; Revision 1.19 fixes (built on top of the 1.18 source - fixes 109-114
; are all still in; see 115-116 at the end of this header): the
; assembler itself now emits the final ~6 KB COM in ONE step, no
; truncation script - the ten bulk buffers became pure offset equates
; into the RAM DOS gives a COM beyond its image (fix 115), so the
; 35.297 zero bytes a plain "ASMC -bin" run used to pad after the
; marker (the "ASMC gives me 40K" report) are gone from the FILE, and
; every offset, every code byte and the whole behavior are the ones
; 1.18 had - the only byte that changes in the image is the stamp's
; version digit.
;
; Revision 1.18 fixes (from a full read of the source; see fixes 109-114 at
; the end of this header): the mouse wheel/right button decoding, the line
; skipped by the first Down after loading, the INT 10h blink call, FillBuf
; read errors and two small trims.
;
; Revision 1.17 fixes the two regressions 1.15 shipped plus an old
; 386-only bug the emulation work surfaced:
;  - the load hang: fix 101 dropped FillBuf's "push ax / pop ax" with
;    the wrong argument - the pair protected the DOS read count from
;    FillBuf's OWN "mov ax,progSize", not from ShowProg (whose "uses
;    ax" covers it). With the count destroyed, RdLine's refill path
;    (EOF test = FillBuf's AX) never saw 0 at end of file and the
;    load pass refilled forever: every file hung at startup (fix 106).
;  - the 386 EOF contract: the SWAR rounds (fix 79) leave GARBAGE in
;    DX, and the refill-EOF exit tested that garbage as the "line
;    ended" flag - RdLine returned AL=1 at a true EOF on the -3 build:
;    a phantom line after the last one, a painted row past the end
;    (the broken status bar on PgDn) and GoLine's End walk grinding
;    on at EOF with a DOS call per line (the "386 hangs scrolling
;    down" report). Fixed at the exit: dx=0 is forced there (107).
; 1.15's real work all stays: WrCntRow paints from the slot's length
; byte (fix 99), the scroll cache is a ring (fix 100), the STDIN Home
; anchor math is folded (fix 102), SMART.INC v2.43 folds the eight
; shift macro bodies (fix 103), and the UASM builds emit genuine
; 8086 encodings (fix 105).
;
; Assemble with ASMC (flat COM, single segment) - the COM comes out
; at its FINAL size (~6 KB) in this one step, fix 115: the bulk
; buffers are offsets into the RAM beyond the image, so there is no
; dup(?) tail to cut any more:
;     ASMC -bin -Fo 4VIEW.COM 4VIEW.ASM          (8088/8086, default)
; 386+ build (immediate shifts + 32-bit string ops; the title bar and
; About say "4VIEW386", fix 68):
;     ASMC -3 -bin -Fo 4VIEW386.COM 4VIEW.ASM
; SMART.INC v3.6 must sit next to 4VIEW.ASM or on the include path.
; NOTE: the high level flow uses ASMC's .SWITCH (fix 24; JWasm and UASM
; do not implement it), so ASMC is the one assembler that builds the
; file as is.
; The classic two-step flow also works (single segment, no .data):
;     ASMC -c 4VIEW.ASM  +  LINK16 /TINY 4VIEW.OBJ,4VIEW.COM;
;
; Revision 1.01 fixes:
;  1. Single-segment image: data declared in .code. With a separate .data
;     segment, ASMC/JWasm "-bin" emits wrong offsets (black screen, wild
;     execution) and plain "ASMC file.asm" needs an external link step.
;  2. Pure 8086 instruction set: no .386 forms (mov dword ptr reg/imm,
;     shl/shr reg,imm>1) that fail to assemble by default.
;  3. RdLine wrote text with STOSB while callers (DrwCnt) had ES=B800h:
;     line text landed on the video page instead of lBuf -> empty content
;     area + garbage in mid-screen. RdLine now stores via mov [di],al.
;  4. DrwSt built stBuf after setting ES=B800h: Cpy/U2A wrote the status
;     text into video memory -> blank status bar. It now builds the
;     buffer with ES=DS first, then paints.
;  5. No parameters used to "view" the console (blocking on keyboard):
;     stdin is now checked with IOCTL; only a pipe/redirection views.
;     Otherwise the help screen is shown.
;  6. Buffered input engine (4 KiB): 1-byte INT 21h reads made big files
;     take minutes (a 385 KB file needed 385.063 DOS calls; now ~190).
;  7. CR at end of line no longer swallows the byte that follows it
;     (peeked byte is pushed back with an unget slot).
;  8. ScrUp cache miss now rescans exactly: it seeks back, resyncs to a
;     line boundary and counts lines, refilling the position cache.
;     (Previously it seeked ~100 bytes back showing a chopped line.)
;  9. Scrollbar click maps thumb row to line exactly; math stays 32-bit
;     (16-bit overflowed with more than ~3.000 lines).
; 10. totLines saturates at 65.535 instead of wrapping.
; 11. Video mode is validated (mode >3 forces mode 3) and the video
;     segment is taken from the BIOS data area (B000h for mono, B800h
;     otherwise). Desktop is cleared to Turbo Vision blue, not black.
; 12. Filenames up to 64 chars (path included), optional "quotes", and
;     unknown options show help instead of being used as a filename.
;
; Revision 1.02 changes (maximum speed on a real 8086 + requested UI):
; 13. MUL/DIV replaced by shifts everywhere the math allows it.
; 14. RdLine fetches bytes inline from bBuf in the common case.
; 15. DrwCnt writes the line text and pads only the remainder.
; 16. Up/Down repaint ONLY the new line (REP MOVSW scroll + one row).
; 17. Keys that cannot change the position trigger no redraw at all.
; 18. mov reg,0 -> xor reg,reg everywhere; Init zeroes the state block
;     with one REP STOSB; no redundant screen clear.
; 19. Title bar (row 1) shows the path and name of the file being viewed.
; 20. Status bar moved down to row 25; the view window shows 23 lines.
; 21. F1 opens a pop-up window (green background, white letters) with
;     exactly the same help shown when 4VIEW runs without parameters.
; 22. On startup 4VIEW saves the whole text page and the cursor; on exit
;     everything is restored exactly as it was.
; 23. Unsigned compares so files with more than 32.767 lines scroll.
;
; Revision 1.03 changes (ASMC high level + direct BIOS keyboard):
; 24. ASMC high level control flow: .SWITCH PASCAL/.CASE/.DEFAULT (Main),
;     .FOR/.ENDF (PgUp/PgDn), .WHILE/.ENDW, .REPEAT/.UNTIL, .BREAK .IF,
;     .IF/.ELSEIF chains. (.STATIC/.INLINE are .CLASS method declarations
;     and do not apply to this procedural COM image; the .INLINE function
;     feature IS used: KeyAvail is a PROTO asmcall { ... } expanded at
;     every call site.)
; 25. No INT 16h any more: the keyboard is polled directly in the BIOS
;     data area at segment 0040h (ring head 001Ah, tail 001Ch, buffer
;     001Eh-003Dh), wrap-around included.
; 26. INT 28h (DOS idle) whenever 4VIEW waits for a keystroke.
; 27. Copyright is 2025-2026 (header, help and About).
; 28. The command line help (-h, /?, no parameters) prints and exits
;     without waiting for a key.
; 29. F10 opens an About pop-up (green background, white letters) with
;     the copyright, the version, the build date and time (@Date/@Time),
;     the CPU target and the ASMC version (__ASMC__).
; 30. The interface is painted BEFORE the file is loaded; the status bar
;     shows "Loading <full path>..." while the file is opened/scanned
;     (full path via INT 21h AH=60h Truename, DOS 3+).
; 31. The last "mov reg,0" became "xor reg,reg"; the End key clamps with
;     an unsigned compare.
; 32. The product name is always 4VIEW; unknown keys cause no repaint.
;
; Revision 1.04 changes (About fix + SMART.INC + 32-bit ops + 8086 speed):
; 33. THE ABOUT (AND F1) WINDOW WAS BLACK: AdvRow expanded to
;     "mov ax,bp" and the pop-up draws cells with STOSW taking the
;     attribute from AH - after the first row advance AH held BP's high
;     byte (0), so every row below the top border was painted black on
;     black. AdvRow now recomputes the 156-2*BP advance in CX (dead or
;     stack-saved at every call site): no helper clobbers AX and no
;     memory operand is read (the save loop runs with DS=video), so the
;     attribute set once survives the whole draw (PopLine re-arms it
;     defensively). PopUp computes its corner offset once (popOff).
; 34. The 386+ build is selected by the assembler itself:
;         USE386 equ (@Cpu AND 1000b)
;     ASMC's Masm-compatible @Cpu has bit 3 (M_386) set only when 386
;     code is generated, so "ASMC -3 -bin ..." is all it takes; the
;     -DUSE386=1 switch and the .386 directive are gone.
; 35. SMART.INC v2.0 is included and drives the 8086/386 split:
;     shl/shr with immediate counts (the private SHLN/SHRN macros are
;     deleted), FastMul for curLine*(LINES_VIS-1) in DrwBar and
;     curLine*100 in DrwSt (both were MUL or a 26-instruction shift
;     chain), multi-operand push/pop and testflag for the button/device
;     bits. Because RENAMEKEYWORD hides the shl/shr operators on the
;     8086, the cell words are precomputed equates (A_CONT or ' ' ...).
; 36. 32-bit string operations wherever the count allows, -3 build only:
;     REP MOVSD/STOSD for the screen save/restore, the desktop clear,
;     both single-line scrolls, the pop-up save/restore rows and the
;     line cache shift; the 8086 build keeps REP MOVSW/STOSW. BLKCP/
;     BLKFIL centralize it, with MOVZX guarding ECX's high word (a
;     stale high word would make REP copy megabytes of garbage).
; 37. RdLine no longer adds to curPos per byte: curPos = bBase+bIdx is
;     an invariant now, materialized once per line (RdLine, SkipLine)
;     or re-anchored by Seek - four instructions per LINE instead of
;     two memory adds per BYTE. The CRLF peek also runs inline from
;     bBuf (no GetByte/UngetByte round trip per line any more). The
;     whole-file scan of CountLines is about twice as fast on an 8086.
; 38. FullPath locates the path length with REPNE SCASB and copies it
;     with the widest MOVSW/MOVSD of the build; DrwCnt no longer clears
;     the 77 cells before rewriting a line (write + pad tail only);
;     PaintStat and DrwHdr pad instead of clearing; DrwClr is ONE
;     contiguous fill over rows 1..23 (they are adjacent in the page);
;     the three copies of the "draw lBuf + pad" loop became WrCntRow.
; 39. Dead state removed (eofF was written in five places and never
;     read); Home/End on the first/last page no longer repaint on
;     enhanced keyboards (the E0h ASCII of extended keys leaked into
;     the "moved" flag); Done's save/restore of ES (already clobbered
;     two lines before) dropped; redundant vSeg stores dropped.
;
; Revision 1.05 changes (386 desktop fill fix + maximum speed on 8086):
; 40. THE 386 BUILD CLEARED THE DESKTOP AS BLUE/BLACK VERTICAL STRIPES:
;     BLKFIL's REP STOSD writes TWO cells per dword (the low and the
;     high word of EAX), but only AX was loaded with the cell word - the
;     second cell of every pair took its character and attribute from
;     the stale high word (exactly the screenshot bug: striped screen
;     while the status bar said "Loading ..."). BLKFIL now duplicates
;     the cell into both halves of EAX (PUSH AX/PUSH AX/POP EAX).
;     BLKCP/BLKFIL/CpyN also use the 386 immediate shift (SHR ECX,2) and
;     CpyN does the MOVZX before the split, one instruction less.
; 41. RdLine's per-byte loop rebuilt: the build mode is decided ONCE
;     per line (the old loop re-tested isFile and hFull with memory
;     compares on EVERY byte), SI walks bBuf with LODSB (12 cycles,
;     no effective address, no bIdx adds), and CX is preloaded with
;     min(77, bytes left in the block) so the end-of-block test is
;     gone from the loop as well: ~62 cycles per byte on an 8086
;     instead of ~171 (2.7x). CountLines (whole-file scan), DrwCnt,
;     ScrDn and the ScrUp rescan all run through here.
; 42. FillBuf no longer seeks (INT 21h AH=42h dropped): the DOS file
;     pointer equals bBase at every entry (open: 0; Seek moves the
;     pointer AND sets bBase=curPos; FillBuf itself advances bBase by
;     the bLen bytes just read), so the seek was one wasted DOS call
;     per block. BUFSZ grew 4096 -> 16384: a 385 KB file now loads
;     with 24 reads instead of 94 reads + 94 seeks.
; 43. SkipLine is gone: ScrUp's exact rescan calls RdLine, which stops
;     at CR/CRLF/LF exactly like the viewer's line semantics (the old
;     SkipLine waited for an LF and swept CR-only files whole).
; 44. ScrUp on STDIN: a pipe cannot be re-read, so scrolling up now
;     reports "no move" instead of replaying the all-zero offset cache
;     (this also removes the only way into the rescan retry with
;     tmpPos=0, which looped forever).
; 45. ParseCmd shows help for ANY option directly: the -h/? letter
;     check was dead code, both paths did STC.
; 46. Version 1.05 (title, help and About); DrwCnt reloads the row base
;     once per row instead of twice.
;
; Revision 1.06 changes (horizontal scroll + no-DOS re-anchoring +
; STDIN ring + wheel/Truename fixes):
; 47. HORIZONTAL SCROLL: Left/Right move the window one column
;     (Ctrl+Left/Right ten columns), hPos is the window start, lBuf
;     now holds up to 255 chars (LBUFCAP) instead of 77, WrCntRow
;     paints [hPos..hPos+77) of each line, Right clamps at HPOSMAX,
;     Home also resets hPos, and the status bar shows the column
;     ("C<n>") whenever hPos>0. The F1 help documents the new keys.
; 48. SeekSoft: re-anchoring the reader inside the buffered 16 KiB
;     block only rewinds bIdx - no AH=42h and no refill. 1.05 called
;     the real Seek per Up line, which zeroed bLen and forced RdLine
;     to refill 16 KiB: one PgUp inside a block did 23 DOS seeks plus
;     up to 23*16 KiB = 368 KiB of re-reading. Now the same PgUp does
;     ZERO DOS calls unless a block boundary is crossed; DrwUp1/
;     DrwDn1/DrwCnt/GoLine/CountLines/Home re-anchor through it too.
; 49. CountLines runs RdLine in count mode (cntMode): the pre-scan does
;     not store the text at all (bp=1 from the entry), ~45 instead of
;     ~61 8086 cycles per byte on the pass that dominates load time.
;     The trailing line without EOL is still counted exactly: the
;     scan compares curPos with the saved line start (tmpPos), so the
;     no-store mode cannot lose it.
; 50. STDIN (pipes/redirection) WAS BROKEN SINCE 1.05: the totLines
;     estimate froze ScrDn after the first line down, DrwDn1's
;     22-line rescan swallowed 23 lines per Down (the view showed every
;     24th line), and PgDn+Draw lost whole pages. A ring with the last
;     RINGN lines (rBuf, 23*256 bytes) now backs the view: line j lives
;     in slot j mod RINGN, DrwCnt paints the ring without re-reading,
;     DrwDn1 paints the slot ScrDn just appended, End streams to the
;     end of the pipe (any key aborts), and Home/Up/PgUp/scrollbar
;     clicks are honest no-ops on a pipe. ScrDn streams without the
;     limit check (EOF decides) and saturates curLine at 65.534.
; 51. FullPath: INT 21h AH=60h needs AL=00h - AL still held the file
;     handle's low byte, so Truename ALWAYS failed and the title never
;     showed the full path. mov ax,6000h fixes it; a zero-length
;     expansion (or DOS 2.x) keeps the name as typed.
; 52. CuteMouse wheel order: wheel down is reported as middle+right
;     (mask 6), which the old bit-2 test caught first - scrolling DOWN
;     scrolled UP. Mask 6 is tested first now; the right button alone
;     scrolls one line down (the old "middle" test was dead code:
;     bit 2 never reached it because the wheel-up test ate it).
; 53. DrwDn1's 22-line rescan needs no push/pop any more (RdLine
;     preserves CX through its uses list); WrCntRow takes DS:SI as the
;     line pointer so the ring slots paint through the same code;
;     version 1.06.
;
; Revision 1.07 changes (word-scan + first-view capture + cleanup):
; 54. WORD-AT-A-TIME CONSUME-ONLY SCANNER: RdLine's count-mode and
;     >capacity loops now eat TWO bytes per iteration. Both CR and LF
;     fall in the unsigned window (b-10)<=3, so each half of the word
;     is tested with one SUB+CMP pair; a hit is re-checked exactly
;     (10=LF, 13=CR, 11/12 VT/FF are plain data). P1's CRLF partner is
;     the ALREADY LOADED AH, so the common CRLF needs no reload; the
;     ten exit cases leave SI on the next line's first byte and the
;     once-per-line bIdx sync is unchanged. ~29 instead of ~45 8086
;     cycles per byte: the 385 KB pre-scan drops from ~1.39 s to
;     ~0.88 s of CPU at 12.5 MHz (0.71 s on the 1.05 loops).
; 55. FIRST-VIEW CAPTURE: CountLines runs its first RINGN lines in
;     store mode and RingAppends them - the pre-scan already parses
;     lines 0..22, so the ring doubles as the initial view buffer.
;     ringView marks it and DrwCnt paints the ring whenever the top
;     line is line 0: the initial Draw AND Home now cost ZERO file
;     I/O (1.06 seeked to BOF, re-read 16 KiB and parsed 23 lines
;     each time).
; 56. RingPaint split out of DrwCnt (one painter, three callers:
;     STDIN, the captured first view, and Home); UngetByte inlined at
;     its two call sites (the proc call cost more than the body); the
;     dead savLine save/restore removed from DrwCnt (nothing inside
;     ever touches curLine).
; 57. End on STDIN executes INT 28h inside the stream loop, so TSRs
;     and multitaskers breathe while long pipes drain.
; 58. Version 1.07.
;
; Revision 1.08 fixes (maximum 8086 performance, load and paint):
; 59. COUNT/CONSUME SCANNER UNROLLED TO FOUR BYTES: two LODSW with the
;     same (b-10)<=3 window tests per iteration. The P1/P2 pair
;     handlers (@@candlo/@@candhi) serve P3/P4 too - the second LODSW
;     leaves SI past the pair and AL/AH in exactly the handler
;     contract - so unrolling costs loop-body bytes, not new exit
;     cases. ~24.25 cycles/byte (1.07: ~28.5), the amortized LOOP now
;     spreads over four bytes.
; 60. STORE SCANNER (DISPLAY PATH) TWO BYTES PER LODSW + STOSB: RdLine
;     sets ES=DS once per call (push/pop around the fast path) so the
;     data halves store with STOSB (11 cycles) instead of MOV [DI],AL
;     + INC DI (16). CR/LF tests per half: CMP 13/CMP 10 (no window,
;     VT/FF are plain data here and the SUB window would need a
;     restore). ~44.5 cycles/byte (1.07: ~61). The @@rcap capacity
;     recheck collapsed into the round check @@sloop; the old
;     single-byte @@cr/@@lf handlers and their GetByte block merged
;     with the @@crhi peek shared with the count scanner.
; 61. WrCntRow PAINT UNROLLED BY TWO + WORD HPOS SKIP: the hPos skip
;     reads LODSW pairs (~23.5 vs ~37 cycles/char), the paint loop
;     stores two cells per iteration (~38.5 vs ~47 cycles/cell) and
;     the REP STOSW pad counts the remaining cells with one MUL-free
;     2*CX(+1) expression. Full repaint of a 77x23 window: ~2.7 ms
;     less on the paint side alone @ 12.5 MHz.
; 62. Version 1.08.
;
; Revision 1.09 fixes:
; 63. VIEW CACHE (vCache): DrwCnt parses every row straight into a
;     23x256 cache (line j lives in slot j mod 23, the ring's own
;     discipline) instead of lBuf - the parse is the copy. wDest in
;     RdLine selects the store target (STOSB follows DI, so slot
;     indirection costs nothing); a hit (curLine == vcTop) repaints
;     the slots through RingPaint with paintBuf=vCache: Left/Right
;     h-scroll and popup close now do ZERO reads, seeks and parses
;     (1.08: 23 parses + 77-skip walk per row). RingPaint is
;     parameterized on paintBuf; wDest/paintBuf are pointers and are
;     deliberately outside the Init-cleared block.
; 64. LINE-START RING (vPos, 32 entries, line j -> entry j and 31)
;     recorded by every cache fill: DrwDn1 with a valid cache
;     (vcTop == curLine-1) reads the new bottom line's start from
;     vPos and parses ONE line into the slot the old top just left
;     (mod 23 they are the same slot) - a Down cost 23 parses in
;     1.08, it costs 1 now; the entry below the view is re-recorded
;     so Down chains stay hot. DrwUp1's hot path (vcTop == curLine+1)
;     parses the new top into the slot the old bottom left (vSlot
;     tracks line mod 23) and DrwUp1 records the new top's vPos
;     entry, so Up/Down zig-zags never go cold either. 24-25 live
;     entries < 32, so vPos entries never alias mid-chain. The entry
;     cursor rides BX/SI/DI (whichever each path has free): DX cannot
;     index memory on the 8086.
; 65. Version 1.09.
;
; Revision 1.10 fixes:
; 66. SLOT LENGTH BYTES: a 256-byte slot (lBuf, ring, vCache) now
;     holds LBUFCAP=254 chars + the NUL + the line's length at
;     slot+255, written once by RdLine at its single exit (a word
;     SUB + a byte store per line) and carried by RingAppend into
;     the ring. WrCntRow reads it and jumps straight to the window
;     start with one ADD (slot+hPos) or pads the whole row when the
;     line ends left of the window: the 1.08 LODSW skip walk, its
;     odd-column case and its NUL-backtrack (@@sl/@@sh) are deleted,
;     no paint can ever read stale slot bytes, and HPOSMAX drops to
;     177 (one column less of scroll range, invisible past the text).
;     hPos=77 on a cache hit: ~41K cycles less per repaint.
; 67. COUNT SCANNER UNROLLED TO EIGHT BYTES: four LODSW pairs per
;     iteration amortize LOOP over 8 bytes (~22.1 vs ~24.25 cycles/
;     byte, -9%): the 385 KB pre-scan drops ~65 ms @ 12.5 MHz. The
;     shared @@candlo/@@candhi handlers serve all eight halves; the
;     byte tail now covers 0..7 residues.
; 68. BUILD NAME: every user-visible string (title bar, About) says
;     4VIEW386 on the -3 build and 4VIEW on the 8086 build.
; 69. Version 1.10.
; 70. LOADING DOTS BLINK: the "..." of the "Loading <file>..." status
;     bar is repainted with the blink bit (attribute or 80h) set right
;     after PaintStat, so the load state is visible on slow machines.
;     Init also force-enables the BIOS blink state (INT 10h AX=1103h
;     BX=0001h, a no-op on PC/XT BIOSes): with blink disabled by an
;     earlier program, bit 7 renders as a bright background instead
;     of flashing and the marker would not blink at all.
; 71. VIDEO MODE RESTORED ON EXIT: Init forces mode 3 for every mode
;     that is not 2/3/7 (the 40-column modes 0/1 corrupted the 80x25
;     layout as well), remembers the user's mode, and Done sets it
;     back. Before, running 4VIEW from any non-text mode left the
;     session stuck in mode 3 after exit. The forced path skips the
;     saved-screen restore: the mode set at entry already cleared
;     the original page, there is nothing left to put back.
; 72. HLL PASS ON THE COLD LOOPS: DrwFrm/DrwBar paint loops use
;     .REPEAT/.UNTILCXZ, the pop-up save/restore row loops
;     .REPEAT/.UNTILZ, and PopLine pads its tail with one REP STOSW -
;     identical or better code, all of it outside the hot paths. The
;     hand-written flow of the hot text loops (WrTxt, WrCntRow, RdLine
;     scanners) stays on purpose.
; 73. SMART.INC V2.3 LEVERAGE PASS: the remaining constant-count shifts
;     written as 1-bit chains use the count form (shl ax,2 in the vPos
;     index math, shr cx,3 in the count scanner's /8, shr cx,2 in
;     CpyN's 386 path): byte-identical code on 8086 and ONE native
;     instruction on the -3 build. vSlot's zero-extension uses movzx
;     (mov al,x/xor ah,ah on 8086, native on 386), and ReadKey/PopUp
;     use the multi-operand push/pop. Nothing else in v2.3 applies:
;     FastIMul targets signed 16-bit constant multiplies (4VIEW's are
;     32-bit, already FastMul 22/100), setfield/getfield need packed
;     bit fields (4VIEW has none) and clrflag/flipflag/maskflag need
;     single-bit state (4VIEW's flags are whole bytes, better served
;     by mov).
; 74. DRY PASS: the two repeated slot patterns are now macros:
;     SLOTPTR reg,base,slot (the AH/AL slot*256 addressing, 8 sites:
;     RingAppend, RingPaint, DrwCnt, DrwUp1, DrwDn1 hot/cold/STDIN,
;     same or fewer instructions than the code it replaces) and
;     VPSTORE reg (the 32-bit curPos store into the vPos ring,
;     6 sites), both emitting exactly the instructions they replace.
;     The U2A quotient-correction loop is a .while, and the
;     scrollbar click drops a redundant totLines==0 test (the
;     unsigned <= LINES_VIS branch right after it already covers it).
; 75. STDIN GOES THROUGH THE BUFFER: hFile is 0 in pipe mode and
;     handle 0 IS the pipe, so the 16 KiB engine (FillBuf/GetByte)
;     now serves streams too. 1.00 paid one DOS call per byte here
;     (the exact problem fix 6 solved for files - a 385 KB pipe
;     meant 385.063 calls) and parsed byte per byte through
;     @@slowin; now it is 24 calls and the LODSW scanners do the
;     parsing. The ioctl check (fix 5) already guarantees handle 0
;     is never the keyboard, so the bulk read can never block on
;     console input. cBuf is gone.
; 76. GOLINE IN COUNT MODE: the End key and the scrollbar jumps
;     walk the file in consume-only mode (cntMode=1): the ~22
;     cycles/byte unrolled scanner replaces the ~44.5 store scanner,
;     since only the line starts are needed - the walk is ~2x
;     faster on big files.
; 77. ZERO-LATENCY KEY LOOP: the BIOS ring is checked FIRST, before
;     INT 28h and the mouse poll - a key that arrived while the
;     previous one was being handled (held keys, auto-repeat) is
;     picked up with no idle call in between; INT 28h and INT 33h
;     run only while really idle.
;
; Revision 1.11 fixes:
; 78. THE STATUS BAR CORRUPTED ITSELF PART-WAY THROUGH THE FILE (the
;     "n option)553/2803 19%on)" screenshot): the cold fills of DrwCnt
;     and DrwDn1 divided curLine by 23 and passed SLOTPTR the QUOTIENT
;     in AL instead of the remainder in DL. Row 0's slot cursor started
;     (curLine/23)*256 bytes late, and the per-row wrap check runs only
;     AFTER a row is parsed - so from curLine 552 on (quotient 24: the
;     data layout puts vPos+tBuf exactly 256 bytes past vCache) row 0
;     parsed the view's TOP line, text and NUL, 256 bytes past the
;     vCache end: straight onto sLn/sKey. sLn read "n option)" (the
;     tail of the '; CF=1 -> ... unknown option' comment line visible
;     on screen) and the same NUL cut sKey to "on)". DS=CS, so the
;     smashed constants stayed broken until the program was reloaded.
;     Both sites now pass DL: the fill mapping (line j -> slot j mod
;     23) matches RingPaint/DrwUp1/DrwDn1's read mapping again and no
;     parse can land outside vCache for any curLine.
; 79. 386 COUNT SCAN GOES LODSD+SWAR: the -3 build now eats FOUR bytes
;     per iteration. cand = (v^0A0A0A0Ah)&(v^0D0D0D0Dh) has a zero byte
;     exactly when a data byte lies in 08h..0Fh (a superset of CR/LF:
;     no false negatives), located with the classic (cand-01010101h)&
;     ~cand&80808080h; a hit re-scans those four bytes with the exact
;     @@cr4/@@lfx handlers (TAB/VT/FF only cost the re-scan). ~7.5
;     instead of ~10.6 cycles/byte: the 385 KB pre-scan drops ~30% on a
;     386DX-25. The 8086 keeps the 8-byte LODSW unroll (fix 67) with
;     byte-identical code.
; 80. 386 STORE SCAN GOES LODSD+STOSD: a dword without CR/LF stores its
;     4 characters with ONE STOSD (~10.5 instead of ~23 cycles/byte) -
;     the parse that PgDn/PgUp and the no-cache repaints pay 23 times
;     per page. Candidate dwords re-scan byte per byte into the shared
;     @@stc/@@stl exits; the 0-3 residue bytes re-round through
;     @@sloop. 8086 code unchanged.
; 81. MOUSE POLL THROTTLE: the idle loop polled INT 33h AX=3 (100-1000+
;     cycles per call, driver-dependent) on EVERY pass; a press lasts
;     >= 50 ms and the loop runs thousands of passes in that time, so
;     polling 1 of 8 passes loses nothing and the idle round costs
;     ~22% less on an 8088. The scrollbar drag loop keeps polling
;     every pass (the button state is needed instantly there).
; 82. Version 1.11.
;
; Revision 1.12 fixes:
; 83. THE 386 STORE SCANNER WROTE ITS RE-SCAN ONE DWORD EARLY: @@swh,
;     the SWAR candidate re-scan of the LODSD store loop (fix 80),
;     kept a copy-pasted "sub di,4" from the count scan's re-scan - but
;     the candidate dword was never stored, so DI already pointed at
;     its store position. Every dword containing a byte in 08h..0Fh (a
;     TAB included) stored its four characters one dword early: the
;     line shifted left four chars per candidate, the writes could run
;     below the slot start (into fName and the previous slot, its
;     length byte included) and the length byte at [wDest+255] could
;     wrap to 0FDh-0FFh. The instruction is deleted: only SI goes back
;     four; DI never moved.
; 84. THE COUNT SCANNER ENTERED ITS LOOP WITH GARBAGE IN AX (the
;     scroll-down hang): @@full's contract is "AX = bytes left in the
;     block", but the fast-path entry (or bp,bp / jnz @@full) jumped
;     there without setting AX - a leftover from fix 76, when GoLine
;     started walking files in count mode. CountLines usually got away
;     with it (its AX holds the curPos high word, 0-7 for files under
;     512 KiB, and the 8086 shr cx,3 masked the mess), but GoLine
;     passes the curPos LOW word: at a line straddling the 16 KiB
;     block edge the scanner ran past the block end BX through the
;     whole segment - on the 386 shr cx,2 turned that into up to a
;     64 KiB runaway (the reported freeze on End and scrollbar jumps),
;     and the 8086 has walked wrong since fix 76 as well. Two
;     instructions, once per line, fix it: AX = BX-SI before the jump.
; 85. rBuf AND vCache MERGED INTO ONE 46-SLOT BUFFER: both were 256-
;     byte slots with the same "line j lives in slot j mod 23"
;     discipline, so the COM keeps its size and one buffer now serves
;     both masters - file mode paints slots 0..22 as the view cache
;     (all the mod-23 logic is untouched), STDIN uses all 46 slots as
;     a ring: 23 LINES OF SCROLLBACK, so Up/PgUp/wheel-up/Home work on
;     a pipe (zero I/O: the lines are already in memory; ScrDn reads
;     the pipe only when the view really reaches the read frontier,
;     so Down after Up consumes nothing; Home lands on the oldest
;     held line). CountLines captures lines 0..22 straight into the
;     slots (the RingAppend copy pass and the proc are gone) and
;     records vPos entries 0..23, so the FIRST Down is hot too.
;     ringView/paintBuf/rBuf are deleted; RingPaint is driven by ringN
;     (23 file / 46 STDIN, set once by Init).
; 86. PROGRESS BAR: the status bar shows a 20-cell bar (columns 58..77)
;     while CountLines pre-scans the file. Init sizes the file with
;     one seek-to-EOF and rewinds, ShowProg paints filled =
;     curPos*20/size with both values normalized by the same right
;     shift (no 16-bit overflow at any size), FillBuf repaints it once
;     per 16 KiB block - 24 repaints on a 385 KB file, ~80 cycles each
;     - and CountLines retires the bar. The "Loading <name>..." text
;     is clamped so it always ends before the bar.
; 87. THE 386 BUILD NO LONGER EMITS THE 8086-ONLY SCANNER: the 8-byte
;     LODSW unroll (@@f8..@@next, fix 67) and its @@candlo/@@candhi/
;     @@crlo/@@clok/@@lflo candidate handlers sat after the `else` of
;     fix 79's if USE386 and were assembled unreferenced on -3. Both
;     halves now live inside their own branch: the -3 COM shrinks and
;     the 8086 object is byte-identical.
; 88. Version 1.12.
; 89. DIAG386 DIAGNOSTIC SWITCH (fix 89, no behavior change at the
;     default 0): the 1.12 scanners, the 16 KiB block-edge handling
;     and the complete vPos/cache state machine of the scroll-down
;     path verify clean in a byte-faithful machine simulation (store
;     and count scanners, block straddles, unget byte, EOF edges, and
;     thousands of consecutive Downs over multi-block files), so the
;     DOSBox freeze of the -3 build cannot be reproduced at the
;     algorithm level and gets bisected on the 386-only code instead:
;     -DDIAG386=1 runs the 8086 scanner halves on -3 (LODSD/SWAR off),
;     -DDIAG386=2 also reverts the REP MOVSD/STOSD and MOVZX forms,
;     leaving code paths identical to the 8086 build. The title and
;     About append "d1"/"d2". Version stays 1.12 (no bug was found
;     in the logic; the switch is an instrument, not a fix).
; Revision 1.13 fixes:
; 90. THE -3 BUILD'S FREEZE AND ITS CRAZY PERCENTAGES: root cause
;     found, and it was NOT 4VIEW. SMART.INC v2.4's FastMul 386+ path
;     emits "movzx eax,ax / imul edx,eax,f": the full product lands in
;     EDX (DX = its LOW word) and AX stays the multiplicand, while the
;     macro's contract is DX:AX = AX*f with DX = the HIGH word. Every
;     repaint divided that broken pair: DrwSt printed percents like
;     "50247%" from the first scroll and its DIV overflowed (the
;     freeze: DOS aborts on INT 0 and the screen stays frozen) once
;     curLine*100 crossed totLines - the 2nd/3rd PgDn on small files,
;     a few dozen held-Down lines on bigger ones; DrwBar died the
;     same way a bit later. The 8086 paths are v2.3's and always
;     right, hence "the 8086 works perfectly". The 1.12 simulation of
;     the viewer's logic was clean all along; fixes 83/84 were real
;     but secondary. THE FIX (now in 1.14, see fix 92): SMART.INC
;     v2.42 repairs the macro with SHLD and both call sites call it
;     unconditionally - 1.13's own inline "movzx eax,ax /
;     imul eax,eax,f" was INCOMPLETE: it fixed AX but never wrote
;     DX, so the garbage pair (and the crazy percentages, now fed by
;     DrwBar's division remainder) survived it.
; 91. Version 1.13.
;
; Revision 1.14 fixes:
; 92. FIX 90 WAS INCOMPLETE - THE -3 BUILD KEPT THE CRAZY PERCENTAGES
;     (plus a wrong scrollbar thumb): "movzx eax,ax / imul
;     eax,eax,f" leaves the product in EAX, of which only AX (the
;     low word) reaches the following 16-bit DIV - DX is a DIFFERENT
;     register and was never written (the fix 90 comment read EAX's
;     internal AH:AL halves as if they were the AX:DX pair; the
;     disassembly of the 1.13 -3 build shows both call sites going
;     imul -> mov bx,totLines -> div with no DX write in between).
;     DrwSt therefore divided (garbage<<16)|low16(curLine*100), and
;     its garbage was DrwBar's own broken division REMAINDER (0..
;     totLines-23): the percent reached ~65.000 instead of the v2.4
;     INT 0 freeze - crazy but no longer fatal; DrwBar's thumb rode
;     curPos' high word. THE FIX: SMART.INC v2.42 completes the
;     macro repair (both 386 paths end with "shld edx,eax,16", so
;     DX really carries the high word; factor 1 collapses to "xor
;     dx,dx"), and both call sites drop the if USE386/else/endif
;     and call FastMul unconditionally again - one source of truth,
;     verified by the new battery (every 16-bit multiplicand x the
;     factor set, comparing the DX:AX PAIR, plus a disassembly check
;     of the emitted bytes). The 8086 paths were always right and
;     stay untouched.
; 93. TWO LATENT SIGNED-COMPARE BUGS (ASMC's .if is SIGNED like
;     MASM's - fixes 23/31 already knew and hand-coded cmp/jae
;     elsewhere; UASM's happens to be unsigned, so the ASMC-shipped
;     and UASM-verified binaries even disagreed on these two):
;     a) WrCntRow tested the line length with ".if (al <= byte ptr
;        hPos)" - a length of 128..254 reads NEGATIVE as a signed
;        byte, so every line longer than 127 chars padded its whole
;        row BLANK at any hPos, 0 included (fix 66's own comment
;        says the low byte decides, but the compare never got the
;        unsigned treatment). Now a hand-coded cmp al,byte ptr
;        hPos / jbe.
;     b) CountLines gated the view capture with ".if (totLines <
;        LINES_VIS)" - a totLines of 32.784+ is negative signed, so
;        the capture ran for EVERY line: SLOTPTR indexed slot bl (up
;        to 255) far past vCache's 46 slots, VPSTORE wrote
;        vPos[totLines*4] wrapping into bBuf, the line TEXT went to
;        that wild wDest, and the scan stayed in the 2x slower store
;        mode (cntMode is set by the == LINES_VIS elseif, which can
;        never fire once totLines is past it). Files under 32.784
;        lines were never affected. Both tests are now cmp/jae
;        unsigned.
; 94. DIAG386 RETIRED: the bisect switch (fix 89) did its job - the
;     freeze root cause is known (fix 90, completed by fix 92) and
;     the instrument is dead weight. SWAP386/WIDE386 collapse into
;     USE386 (they both equal it at DIAG386=0, so the binaries are
;     unchanged), the -DDIAG386 builds, their title/About strings
;     and the 25-line header block are gone.
; 95. RINGPAINT'S WRAP LIMIT IS LOOP-INVARIANT: the per-row slot
;     check recomputed ringN*256+vCache with "mov ax,ringN / shl
;     ax,8" - EIGHT macro-expanded 1-bit shifts on an 8086 - 23
;     times per repaint. The limit is computed once before the loop
;     into DX (free: WrCntRow never touches it), ~250 instructions
;     less per full repaint on the 8086.
; 96. BRANCHLESS vPos WRAP: "add dx,4 / .if (dx >= VPOSN*4) xor
;     dx,dx" becomes "add dx,4 / and dx,7Fh" in DrwCnt and DrwDn1's
;     cold fill - the entries are multiples of 4 in 0..124, so the
;     AND wraps 128 to 0 exactly like the branch did, one
;     instruction less per row and no compare.
; 97. THE COM FILE STOPS CARRYING ~35 KB OF ZEROS: fName/lBuf/stBuf/
;     bBuf/cache/svScr/popSave/vCache/vPos/tBuf move to a dup(?)
;     tail behind the FILEEND marker, and the shipped COMs are cut
;     right after it: ~41 KB -> ~6 KB, seven times fewer bytes to
;     load from a floppy (the fix 85/87 size ethos). The assembler
;     itself pads the emitted file with zeros up to the last
;     declared item (ASMC's bin writer only skips WHOLE BSS segments
;     and this is a single-segment COM), so the cut is the second
;     step: search the file for "<4VIEW14>" and truncate right
;     after it - the marker is the last initialized byte. Nothing
;     breaks if the step is skipped: the zeros are just ballast. A
;     write-before-read audit per buffer says only vCache's zeros
;     are load-bearing (the EOF rows of short files, STDIN slots
;     below the first fill, ring slots beyond a short pipe must
;     paint blank), so Init now clears it once with BLKFIL;
;     everything else is written before it is ever read.
; 98. Version 1.14 (needs SMART.INC v2.42).

; Revision 1.15 fixes:
; 99. WrCntRow PAINTS FROM THE LENGTH BYTE - the per-character NUL
;     probes leave the loop. The slot's byte 255 (fix 66) is written
;     by every RdLine exit, so avail = len - hPos is exactly the
;     number of REAL chars the window can show: a full row (avail >
;     LINEWID) paints 38 unrolled pairs plus the 77th char with FIVE
;     instructions per pair instead of nine (no lodsb/or/jz chain),
;     a short row paints its avail chars and pads the rest with one
;     REP STOSW (the pad count waits on the stack while LODSB runs),
;     and the NUL position is never read at all - the 1.14 exit zoo
;     (@@o1/@@o2/@@o3 and their pad arithmetic) is gone. About a
;     fifth less time inside the paint loop on an 8088, and one
;     third fewer instructions; the painted cells are identical for
;     every (len, hPos, content) combination - proven exhaustively
;     by scripts/sim_wrcntrow.py on both builds.
; 100. THE SCROLL CACHE IS A RING: the old linear buffer shifted
;     (CACHE_SZ-1)*4 = 180 bytes on EVERY CachePos once full - and
;     the GoLine/End walks call it once per line, so an 8088 walking
;     to the end of a 10.000-line file paid ~2.400 cycles per line
;     for the shift alone, more than double RdLine's consume scan.
;     cHead (the next write slot) turns the drop-oldest shift into
;     one overwrite: the most recent entry is always cHead-1, ScrUp
;     pops by decrementing cHead (the wrap is a single AND), and
;     writing after pops refills the popped slots top-down (LIFO -
;     a Down right after an Up re-pushes the same value). CACHE_SZ
;     grows 48 -> 64 (branchless mask, +64 BSS bytes inside the
;     dup(?) tail: the COM does not grow) and the fast-path Up chain
;     is 64 deep now.
; 101. TWO REDUNDANT REGISTER SAVES RETIRED (a third, FillBuf's AX
;     pair, was wrongly retired with them - the misreading is fixed
;     and documented in 106): the PgDn loop pushed CX around ScrDn
;     although ScrDn - unlike ScrUp, whose SeekSoft can fall into
;     the CX-clobbering Seek - never touches CX; and GoLine's walk
;     pushed CX although both callees preserve it (RdLine via uses,
;     CachePos never loaded it - and the ring leaves it with no
;     string op at all).
; 102. STDIN HOME'S OLDEST-LINE MATH: cmp RSLOTS/jbe/sub/jmp/xor
;     collapses to sub RSLOTS/jae/xor - the borrow IS the "fewer
;     than 46 lines held" case. Two instructions and a label less,
;     same anchor as ScrUp's.
; 103. SMART.INC v2.43: the eight 8086 shift macros each repeated
;     the same 15-line body and differed only in the emitted
;     instruction - the body now lives once in the internal __SHx
;     helper and every macro is a two-line wrapper (SAL keeps its
;     own ??sal; it encodes as SHL anyway). Expansions are
;     byte-identical to v2.42 on the full 8086 battery; only the
;     negative-count error text became uniform.
; 104. Version 1.15 (needs SMART.INC v2.43); the COM cut marker is
;     "<4VIEW15>".
; 105. THE SHIPPED "8086" COMS WERE NOT: UASM's instruction table
;     tags the group-1 rows that emit opcode 83 (reg/mem,imm8 - a
;     80186-only form, introduced with the 186) with P_86, so every
;     UASM-assembled .8086 binary silently carried 186-only code -
;     77 sites in the 1.14 COM (cmp/add/sub/and with immediates in
;     Main, RdLine, DrwCnt, U2A...). On a real 8088/8086 those bytes
;     decode as garbage; ASMC, the reference toolchain, is CPU-
;     strict and always emitted the legal 05/81 wide forms, which is
;     why the sources were never wrong - only the convenience COMs
;     of the 1.11-1.14 rounds were. THE FIX lives in the verifier
;     (scripts/uasm8086_83fix.patch): the two table rows become
;     P_186 and the codegen table walk now skips entries whose
;     minimum CPU exceeds the current one, so .8086 falls through to
;     the 80/81 encodings (the AX short forms return too). The -3
;     target keeps opcode 83 (legal there) and rebuilds byte-
;     identical modulo the build stamp; the 8086 COM contains ZERO
;     opcode-83 bytes now, at ~53 bytes more (the wide immediates).
;     This round's other diffs were re-verified on the fixed build.
; 106. THE LOAD HANG, OR: FIX 101 MISREAD FILLBUF'S PUSH. RdLine's
;     refill path is "call FillBuf / or ax,ax / jz @@eof" - the DOS
;     read count IS FillBuf's return value and 0 means EOF. The
;     push/pop around the progress-bar call never guarded AX against
;     ShowProg (its "uses ax" does that); it guarded the count
;     against FillBuf's own "mov ax,progSize" two lines below. With
;     the pair gone, FillBuf returned progSize's low word: at a real
;     EOF the DOS read returns AX=0, but the test compared progSize
;     - nonzero for every file - so the scanner refilled forever and
;     4VIEW hung during the load. STDIN truncated instead: progSize
;     is 0 there, so every refill looked like EOF and pipes died at
;     the first 16 KiB block. The push/pop is back, byte-for-byte
;     the 1.14 pair; the other two fix-101 saves (PgDn's CX, GoLine's
;     CX) were re-audited call tree by call tree and stand. The
;     other 1.15 fixes re-verified: WrCntRow simulator 10.680 cases
;     0 failures, ring-cache simulator 3.000 walks OK, SMART.INC
;     batteries byte-identical.
; 107. THE 386 EOF CONTRACT, OR: FIX 79 FORGOT DX. RdLine's exit
;     reason lives in DX (0 = EOF, 1 = EOL) and the shared @@dones
;     epilogue decides AL from it. The 386 SWAR rounds (fix 79) run
;     their candidate test THROUGH DX - "mov edx,eax / ... / not
;     edx / and eax,edx" - and the no-candidate path (jz @@fwn)
;     leaves SWAR garbage in DX. The 8086 rounds only touch AL/AH,
;     so the contract survived there. On -3, a refill that lands on
;     EOF right after a SWAR round reached @@eof with DX != 0: the
;     epilogue reported "line read" (AL=1) at a true EOF. Three
;     symptoms: CountLines counted a phantom line after the last
;     one; DrwCnt painted a row past the end instead of clearing it
;     (the corrupted status-bar rows on PgDn); and GoLine's End/
;     scrollbar walk - ".break .if (!al)" - kept going at EOF, one
;     CachePos + RdLine + DOS read per remaining line, up to 65.535
;     bogus iterations: the "386 se cuelga al hacer scroll" hang.
;     Fix 84 (1.14) had repaired the sibling AX contract of the
;     same resume path but missed DX. THE FIX lives in the refill's
;     EOF branch: "jnz @@rfin / xor dx,dx / jmp @@dones" - the EOF
;     arrival forces its exit reason to 0 and skips the dead label;
;     every EOL exit keeps writing dx=1 itself. 2 bytes more on both
;     builds, and the first attempt (an xor AT the @@eof label) was
;     wrong - @@donef falls through it and every EOL exit would have
;     reported EOF; the Unicorn harness caught it immediately. Found by the
;     Unicorn harness (scripts/emu_hang.py): the 386 counted 386
;     lines where the 8086 and the reference count 385; after the
;     fix both builds agree on every line boundary.
; 108. Version 1.17 (still SMART.INC v2.43); the COM cut marker was "<4VIEW17>".
; 109. MOUSE: MousePoll used TESTFLAG with MASKS (6/4/2) but SMART.INC's
;     TESTFLAG takes a BIT INDEX: "testflag bl,6" tested bit 6 (40h),
;     "testflag bl,4" bit 4 (10h) and "testflag bl,2" bit 2 (04h = the MIDDLE
;     button). Net effect: wheel up (middle) scrolled DOWN, the plain right
;     button did nothing. Now plain TEST with the real masks: middle+right
;     (BL and 6 = 6) = wheel down, middle alone = wheel up, right alone =
;     one line down, bit 0 = left click.
; 110. CountLines recorded vPos entry 23 AFTER reading line 23, i.e. the
;     start of line 24: the first Down after loading painted line 24 where
;     line 23 belongs and left the view cache inconsistent. It is recorded
;     right after line 22 is captured (curPos = start of line 23) and
;     count-only mode starts one line earlier too (line 23 is no longer
;     parsed in store mode for nothing).
; 111. Init: "INT 10h AX=1103h BX=1" is SET BLOCK SPECIFIER (font maps), not the
;     blink switch. AX=1003h BL=1 (toggle intensity/blink: blink) is what
;     fix 70 meant. A VGA that honors 1103h with BL=1 maps attribute-bit-3-
;     clear text to an empty font block.
; 112. FillBuf: with CF=1 after AH=3Fh AX holds an error code, which was
;     stored as the byte count; now an error reads as EOF (AX=0).
; 113. Cpy copies the NUL with the data and backs DI onto it (4 instructions
;     per char instead of CMP [SI],0 + JZ + LODSB + STOSB + JMP); CpyN on
;     the 8086 build loses a dead PUSH AX / MOV AX,CX / POP AX.
; 114. Version 1.18; the COM cut marker is "<4VIEW18>" (update the script
;     that truncates the COM at the marker).
;
; Revision 1.19 fixes:
; 115. THE ASSEMBLER ITSELF NOW EMITS THE ~6 KB COM. Fix 97 moved the
;      ten bulk buffers (fName/lBuf/stBuf/bBuf/cache/svScr/popSave/
;      vCache/vPos/tBuf, 35.297 bytes) to a dup(?) tail behind the
;      FILEEND marker and cut the SHIPPED COMs right after it - but a
;      plain "ASMC -bin" run pads the single-segment image with zeros
;      up to the LAST DECLARED ITEM, so an uncut build is 41 KB of
;      which 35.297 are ballast zeros (the "a ti el .COM te da 5K y
;      ASMC me da 40K" report): the cut was a second, manual build
;      step the source did not perform. The ten buffers are now pure
;      offset EQUates into the RAM DOS gives a COM beyond its image -
;      exactly where the cut COM already kept them at runtime (same
;      footprint, same write-before-read audit, vCache still cleared
;      by Init) - so there is NO declared item after the stamp any
;      more: ASMC, JWasm and LINK16 /TINY all emit the final-size COM
;      in one step and the stamp is just a version marker now. The
;      equate chain reproduces the dup(?) offsets byte for byte (no
;      alignment changes), so both builds come out IDENTICAL to 1.18
;      except the stamp's version digit - verified on ASMC 2.41 and
;      UASM 2.57 (8086 and -3) by image comparison.
; 116. Version 1.19 (needs SMART.INC v2.43); the image stamp is
;      "<4VIEW19>".
;
; Revision 1.20 fixes:
; 117. SEEK FOLDS INTO SEEKSOFT: the real-seek body had exactly one caller
;      left (SeekSoft's @@hard jmp) and duplicated the isFile guard, the
;      hFull=0 (a DEAD store there: SeekSoft's entry had already cleared
;      it) and the bBase/bLen/bIdx reset. The body is now SeekSoft's
;      @@hard tail - and it PRESERVES CX: push cx/pop cx around the AH=42h
;      costs 2 bytes once, so NO caller clobbers CX any more. Main's PgUp
;      loop drops its push/pop (23 per press) and the "CX survives ScrDn
;      but only ScrUp can reach the CX-clobbering Seek" caveat of fixes
;      101/103 retires: both directions keep CX now.
; 118. BUFSZ 16 KiB -> 32 KiB. The old reason not to ("32 KiB would grow
;      the COM by 16 KiB", fix 41) died with fix 115: bBuf is a RAM
;      offset beyond the image, so the FILE stays ~6 KB. 12 DOS reads per
;      385 KB instead of 24 - half the AH=3Fh overhead and half the
;      @@refill round-restarts on the load pass. The segment is 64 KB for
;      a COM either way; BMEMTOP reaches 57.884 of 65.534 and the deepest
;      call chain (Init -> CountLines -> RdLine -> FillBuf -> ShowProg)
;      uses under 100 bytes, so ~7.6 KB of stack stay free.
; 119. INIT CLEARS ONLY THE SLOTS IN USE: vCache was always cleared
;      RSLOTS*SLOTSZ = 11.776 bytes, but file mode reads slots 0..22
;      (ringN = 23). The ringN setup moves ABOVE the clear and CX becomes
;      ringN*256: file mode clears 5.888 bytes - the 8086 load pass saves
;      ~62.000 cycles (~5 ms @ 12.5 MHz). STDIN still clears all 46. No
;      read exists below the ring in either mode (RingPaint wraps at
;      ringN, the file paths index 0..22).
; 120. WRCNTROW'S PAINT LOOP UNROLLED BY TWO: the 1..76-char rows (most
;      real lines - the 77-char @@full case was already paired) now eat
;      two chars per iteration: ~45.5 instead of ~54 8086 cycles per
;      char. shr cx,1 leaves the pair count and CF = odd char, the odd
;      char is painted first, jcxz catches the one-char lines. The pad
;      count still waits on the stack while LODSB runs. A 23-row repaint
;      with 40-char lines drops ~7.700 cycles.
; 121. RDLINE'S REFILL SHARES THE FRESH-BLOCK RECOMPUTE: the entry and
;      @@rfin both did "mov si,bBuf [+bIdx] / mov bx,bLen / add bx,bBuf /
;      mov ax,bx / sub ax,si / or bp,bp / jnz @@full". The block is now
;      @@fx behind the entry's "add si,bIdx" (FillBuf left bIdx=0, so
;      @@rfin just reloads SI and jumps there): 11 bytes less and the
;      @@full entry contract is stated once.
; 122. DRWUP1'S SLOT WRAP IS DEC/JNS: ".if (vSlot) dec .else mov 22" cost
;      cmp+je+dec+jmp+mov; dec vSlot / jns / mov 22 is 3 instructions (the
;      0 -> 0FFh wrap sets SF). Same result for every vSlot 0..22.
; 123. PARSECMD'S TWO NAME LOOPS MERGED INTO ONE: quoted and unquoted
;      names differ only in their terminator (quote vs space/tab). One
;      loop with BH as the quoted flag serves both, and LODSB reads both
;      (the unquoted path paid "mov al,[si] / inc si" - LODSB is the same
;      in 1 byte; SI is dead after the loop either way).
; 124. SAVEPOS/RESTPOS MACROS: the 32-bit curPos save/restore pattern was
;      written out at five save and three restore sites (DrwUp1, DrwDn1,
;      DrwCnt, ScrUp, CountLines). Two macros now emit exactly the
;      instructions they replace (the SLOTPTR/VPSTORE pattern of fix 74);
;      DrwCnt's AX/DX variant even loses 4 bytes - the AX form of
;      "mov reg,mem" is one byte shorter than the DX form.
; 125. DrwHdr's header comment still said "1.17" - now version-agnostic.
; 126. Version 1.20 (still SMART.INC v2.43); the image stamp is
;      "<4VIEW20>".
; 127. THE CONSUME SCANNER PARKED A BYTE AND SKEWED curPos BY 1: the
;      8086 unroll's CR-at-P2/P4/P6/P8 case jumped straight to @@crhi,
;      whose GetByte peek is only EXACT at a block edge (there the byte
;      lands at bIdx 0 of the fresh block, so curPos = its position).
;      MID-block, GetByte advanced bIdx PAST the byte it pushed into the
;      unget slot: RdLine exited with curPos = next line's start + 1 and
;      the next line's first char parked in hByte. The next RdLine
;      repainted the text fine, but every curPos OBSERVER in that window
;      saw the skew: GoLine's cache entries (End, scrollbar clicks) and
;      its final curPos, and SeekSoft - which clears the unget slot -
;      then re-anchors bIdx one byte INTO the line, so the first painted
;      row lost its first character. Only CR-only line endings were
;      exposed (CRLF consumes the LF, LF-only never reaches @@crhi), and
;      only when the CR sat at an EVEN slot of the 8-byte round. Found
;      by the new Unicorn battery (scripts/verify_120.py): GoLine walks
;      disagreed with the reference splitter by exactly 1 on 9 of 20
;      positions - byte-for-byte the same on the 1.19 binaries, so the
;      bug predates this pass. THE FIX: @@candhi's CR case gets its own
;      @@crh2 with an INLINE mid-block peek (like the store scanner's
;      @@c2); only si>=bx still falls to @@crhi. The 386 build is
;      untouched - its SWAR rounds re-scan candidates byte per byte.
; 128. KEYAVAIL IS A PLAIN MACRO: the .INLINE "PROTO asmcall { body }"
;      form was an ASMC-only extension nobody else parses. A macro
;      expands the same six instructions at the same three call sites,
;      so the emitted code is identical (verified: both builds differ
;      from the PROTO form in the About box time stamp only) and the
;      source loses its one hidden-language-feature dependency. The
;      .SWITCH PASCAL dispatcher of fix 24 stays - it is documented
;      ASMC high level flow, not an accident.
;
; Revision 1.21 fixes:
; 129. GETBYTE'S BLOCK TEST WAS SIGNED (an 118 fallout): fix 118 doubled
;      BUFSZ to 8000h, and ".if (bx>=bLen)" is a SIGNED compare in
;      ASMC (fixes 23/31/93 already knew) - a FULL 32 KiB block's bLen
;      is 8000h, which reads as -32768, so EVERY mid-block GetByte of
;      the unget path took the refill branch: bBase jumped a full
;      block ahead (the DOS pointer stays consistent - no crash) and
;      each consumed byte skipped up to 32 KiB of file. The path only
;      wakes for CR-at-block-edge / >254-char / STDIN-unget lines, so
;      plain CRLF text never noticed - but a CR in the LAST byte of a
;      full block turned every following line into garbage and the
;      line count with it (machine-simulated: a 200 KB corpus with CRs
;      at 32767/65535/... counted 2 lines instead of 7 on BOTH builds).
;      cmp bx,bLen / jb is the unsigned form fix 93 taught everywhere
;      else; one instruction pair, no .if expansion.
; 130. FIX 127'S BLOCK-EDGE CLAIM WAS FALSE - CURPOS RODE 1 BYTE LATE
;      WITH A PENDING UNGET. @@crhi parks the peeked byte in the unget
;      slot, but GetByte had already INC'd bIdx PAST it: curPos =
;      bBase+bIdx = P+1 while the ungot byte sits at P, so vPos line
;      starts, CachePos entries and every SeekSoft re-anchor landed 1
;      late - and SeekSoft (which clears hFull and re-reads from
;      bBuf) then SKIPPED the next line's first character. @@dones now
;      subtracts the pending unget after the curPos pair is stored
;      ("cmp hFull,0 / je / dec word ptr curPos"): DEC leaves CF
;      alone (the ADC into curPos+2 runs BEFORE the adjust, and bIdx
;      is always >= 1 when hFull is set, so the DEC cannot borrow
;      either). The invariant is now what SeekSoft's comment always
;      claimed: the unget slot holds the byte AT curPos. Verified by
;      simulation: the P/P+1 skew on the block-edge corpus is gone
;      and the line starts land exactly on the reference.
; 131. THE -3 BUILD FROZE PRE-386 MACHINES "AL ARRANCAR" - CPU GUARD.
;      Every 386-only startup path (Init's BLKFIL/BLKCP pop eax /
;      movzx ecx, CpyN's REP MOVSD, the LODSD/SWAR scanners, FastMul)
;      was re-verified instruction by instruction with a byte-faithful
;      machine simulation over the edge corpora (block-edge CR/CRLF,
;      254/255/256-char lines, 08h-0Fh storms, 200-300 KB files,
;      STDIN): the load pass is clean and NO in-code -3-only freeze
;      exists. The one reproducible startup freeze is running the -3
;      image on a lesser CPU - a real 8088/286, or an emulator
;      profile with cputype=8086/286 (the exact mismatch class of fix
;      105): the first 66h/0Fh byte (BLKFIL's pop eax, or BLKCP's
;      movzx ecx) derails instantly - 0Fh is POP CS on an 8086 - and
;      the machine hangs with the chrome half-drawn, while the 8086
;      build runs everywhere. The .startup code now probes the CPU
;      BEFORE any 386 instruction: the classic pushf/popf ladder
;      (clear flag bits 12-15: an 8086/186 keeps them stuck set; set
;      NT: a 286 clears it, a 386 keeps it) uses ONLY 8086-safe
;      instructions, so it executes on anything; a pre-386 CPU now
;      gets "This build requires a 386 or higher CPU." and exit code
;      1 instead of a frozen machine. On a real 386 the probe costs
;      ~20 cycles once and restores the caller's flags (NT cleared
;      back: a stuck NT breaks interrupt returns).
; 132. Version 1.21; the image stamp is "<4VIEW21>". SMART.INC stays
;      at v2.43 (re-verified: the shld/imul FastMul DX:AX contract and
;      the 8086 paths are correct and untouched this round).
;
; Revision 1.22 fixes:
; 133. THE 386 SWAR TAIL IS LEA+NOT (one op less per dword). Both
;      386 scanners closed the candidate test with
;      "mov edx,eax / sub eax,01010101h / not edx / and eax,edx /
;      and eax,80808080h / jcc": four ops after the cand AND. The
;      cand value only needs to survive ONCE - into the ~cand factor
;      - so the tail is now "lea edx,[eax-01010101h] / not eax /
;      and eax,edx / test eax,80808080h / jcc": LEA computes cand-1
;      into EDX while EAX KEEPS cand, the NOT flips EAX in place
;      (EDX is free after the AND), and TEST asks the branch question
;      without the dead AND clobber - same (cand-1)&~cand&mask, three
;      ops instead of four, one byte less per site. LODSD+8 ops+TEST
;      is the floor of this formula on the 386's 2-cycle ALU. Both
;      builds' 8086 paths are untouched (their LODSW halves test
;      bytes directly).
; 134. LOOP IS THE SLOW LOOP ON -3 (DEC/JNZ everywhere the 386 runs).
;      The 386 takes LOOP in 11 cycles but DEC r16 + JNZ in 2+7; the
;      486 (5 vs 2) and everything after only widen the gap (LOOP is
;      microcoded there). Every loop the -3 build executes is
;      DEC/JNZ now: the store scanner's dword tail (@@swn), the count
;      scanner's dword tail (@@fwn), WrCntRow's pair loops (@@pp
;      partial rows, @@p full rows - the hottest paint code) and the
;      @@t4b byte tail, all under if USE386 so the 8086 build keeps
;      its LOOP (17 cycles there, DEC+JNZ would be 3+16 - LOOP wins
;      on the 8086, and fix 67's unroll-8 already halved the toll).
;      Net: ~0.5 cycles/byte off both the load pass and every
;      repaint parse on 386+.
; 135. THE RE-SCAN TAILS TESTED AL TWICE (both builds). "@@dr" and
;      "@@t4b" ran "sub al,10 / cmp al,3 / ja data / cmp al,3 / je CR"
;      - but the JA branch preserves the CMP's flags, so the second
;      CMP recomputed the question the JE already answered: 2 bytes
;      and 2 cycles per re-scanned byte for nothing. Deleted; the
;      VT/FF fall-through still lands on the countdown tail.
; 136. THE 13 DUPLICATED LINE-EXIT STUBS ARE 4 CANONICALS. RdLine
;      grew one "mov dx,1 / jmp @@donef" (or dec si/inc si first)
;      stub per exit site - thirteen copies of three shapes. The
;      canonicals: @@lfx (consumed, SI already right - was @@stl,
;      @@c1e, @@l2, the CR-only tails of @@stc/@@c2/@@cr4/@@crh2 and
;      @@crlo's CRLF arm), @@decf (the partner byte opens the next
;      line - was @@c1, @@l1, @@crlo's CR arm), @@cr4e (CRLF eat -
;      was @@stce, @@c2e, @@crh2e) and @@crd2 (DX=1 to @@dones - was
;      @@slf, @@scrd). ~40 bytes less; the 8086 @@lflo keeps its
;      zero-hop DEC SI fall-through into @@lfx (fix 67's hot path),
;      and the count-mode hot exits stay direct: CRLF ends at
;      @@cr4e, LF at @@lfx. Store-mode exits pay one extra short
;      jump (~3 cycles per line, the 23-line capture gains nothing
;      measurable).
; 137. THE CPU GUARD FAIL PATH IS THE FALL-THROUGH. "jz @@oldcpu /
;      jmp @@cpusok" inverted to "jnz @@cpusok" with @@oldcpu right
;      below: 3 bytes less, the 386 pass path unchanged (one taken
;      JNZ), the pre-386 path one branch less.
; 138. Version 1.22; the image stamp is "<4VIEW22>". A 2x unroll of
;      the 386 SWAR loops was modeled and REJECTED before this
;      release: a candidate dword rescan consumes an untested dword,
;      so the pair accounting shifts parity and the round can
;      overrun its block-end bound; the whole-pair (dx=8) rescan
;      fixes slot A but the odd-dword peel then needs a different
;      continuation, a third SWAR copy and a duplicated byte-scan
;      body - ~110 bytes for ~7% on top of fixes 133+134. Not worth
;      it; the formula floor plus DEC/JNZ keeps the 386 load pass
;      where it needs to be.
;------------------------------------------------------------------------------
option dotname
.model tiny
.stack 256

;------------------------------------------------------------------------------
; CPU target of this build. ASMC's Masm-compatible @Cpu has bit 3 (1000b,
; M_386) set only when 386 code is being generated, so the -3 switch alone
; selects every 386-specific part below (fix 34). -DUSE386=1 is gone.
;------------------------------------------------------------------------------
USE386  equ (@Cpu AND 1000b)

;------------------------------------------------------------------------------
; 386-only parts below are selected by USE386 alone: the DIAG386
; bisect switch of fixes 89-90 retired in fix 94 once the freeze's
; root cause was found (SWAP386/WIDE386 both equalled USE386 at the
; default DIAG386=0, so the binaries are unchanged).
;------------------------------------------------------------------------------

;------------------------------------------------------------------------------
; 3.00 (261): the include stays OUTSIDE .code - SMART.INC v3.x's ??jxx
; escapes only assemble there. And 3.00 (262) keeps the two bare
; ".break .ifnz" forms OUT (Main's poll and ReadKey): with SMART.INC
; v3.4+ renaming the conditional jumps, ASMC emits those bare-flag
; breaks with INVERTED polarity - the 2.13 freeze. The raw "jnz @F"
; replacements ride the __Jcc macro, whose polarity is always right.
;------------------------------------------------------------------------------

include smart.inc               ; shl/shr imm, movzx, FastMul, push/pop
                                ; multi, setflag/testflag (Guti, v2.43 ->
                                ; v3.x). Include AFTER the CPU is
                                ; selected: @Cpu is read here (8086:
                                ; shifts expand 1 bit at a time,
                                ; MOVZX/MOVSX are emulated; -3: the
                                ; native forms pass straight through).
                                ; 3.00: stays outside .code (261) - and
                                ; no bare ".break .ifnz" below (262).

;------------------------------------------------------------------------------
; 3.09 / 3.15: JFAST=1 hands FORWARD and external conditional jumps to the
; assembler when SMART.INC supports it. SMART.INC v3.4-v4.02 turned EVERY
; forward Jcc of the 8086 build into "j<inv> over / jmp target": +3 bytes
; each and the common (not-taken) path became a TAKEN jump (16 clocks
; instead of 4) inside RdLine/CountFull/WrCntRow. The 386 build never
; needed it (SMART.INC passes Jcc through there).
; 3.15: SMART.INC 4.03 introduced JNATIVE; the shipped copy is still 4.02
; (__SMART_INC__=402). Call JNATIVE only when available; on 4.02 and
; earlier keep the safe SMART trampolines (never "jump destination too
; far"). Set JFAST to 0 only if the extra 3 bytes per forward jump matter
; more than the cycle cost of the trampoline on the common path.
;------------------------------------------------------------------------------
JFAST   equ 1
ifdef __SMART_INC__
if JFAST
  if (__SMART_INC__ GE 403)
        JNATIVE                 ; SMART.INC 4.03+: hand forward Jcc to assembler
  endif
  ; else: SMART.INC <= 4.02 - trampolines remain (correct & safe)
endif
endif

.code
org 100h
ORGSTART        label byte              ; 3.00 (267/272): offset 100h,
                                        ; EVEN - the pad counts below
                                        ; diff their offsets against it

VERMAJ      equ 3                       ; product version 3.78
VMIN        equ 78                      ; 3.78 two-phase spill (blue window first: create the temp at boot, copy the pipe AFTER the chrome paints) + a fill-flush accumulator (pack BUFSZ before each write: short pipe chunks cost one write instead of one per chunk) + smartpp's P4/P8 (shr ax,4 in USE386, or al,al -> test al,al). Previous: 3.77 spill to temp file. Previous: 3.76c fixes (slot off-by-one, curLine=1, RingPaint's RingRd-clobbered DI).
                                        ; (the 3.12
                                        ; 8000-line scan cap replaced by a
                                        ; progress watchdog + ESC poll, the
                                        ; landing claim gated on curPos >=
                                        ; tmpPos, the note walk clamped to
                                        ; the ring - the "se queda clavado"
                                        ; desync class); 3.48 text PgUp
                                        ; round (SEEKBACK
                                        ; materializing seeks + the End
                                        ; page-note walk + the cCnt depth
                                        ; gate; 3.47: full review - the
                                        ; "FOUND, NOT CHANGED" bullet
                                        ; retracted - DoSearch/AskSrch/
                                        ; GotoBm were already hex-gated;
                                        ; full pass, no new bugs; three
                                        ; optimizations rejected with
                                        ; rationale); 3.46: the hex PgDn
                                        ; re-anchor + PgUp note gates;
                                        ; 3.45: SMARTPP wake labels + P8;
                                        ; 3.44: HexRow + the hex one-row
                                        ; slide; (3.30
                                        ; history: VMIN rode the 3.28 value
                                        ; through the whole 3.29 round - the
                                        ; title bar, the F1 help and the About
                                        ; box printed "3.28" in a build
                                        ; whose stamp said 4VIEW329; all
                                        ; three strings ride VMIN)
; 3.17: LINES_VIS is the COMPILE-TIME maximum content rows supported.
; Runtime height is linesVis (set in Init from BIOS 40h:84h).
; Title=row 0, content=1..linesVis, status=linesVis+1. Total = linesVis+2.
LINES_VIS   equ 48                      ; max content rows (mode co80,50 = 48 content)
CACHE_SZ    equ 64                      ; scroll cache entries - a ring of
CACHE_MSK   equ CACHE_SZ-1              ; line starts since fix 100
BUFSZ       equ 12288                   ; 12 KiB (3.23: was 16 KiB since
                                        ; 3.17 - 4 KiB went to fund the
                                        ; wider svScr that
                                        ; variable-width modes need: the
                                        ; save/restore page grows from 9600
                                        ; to 12672 bytes and the whole chain
                                        ; must stay under the 64 KiB segment
                                        ; with the same stack headroom).
                                        ; BACKSCAN follows BUFSZ; 8 reads
                                        ; per 96 KB (fix 42).
                                        ; the file since fix 115 (bBuf is a
                                        ; RAM offset): 12 reads per 385 KB
                                        ; (fix 42: buffered reads)
BACKSCAN    equ BUFSZ                    ; 3.01: End seeks to fileSize-
                                        ; BACKSCAN and walks the tail (one
                                        ; FillBuf) instead of from BOF
                                        ; (seconds on a big file). Covers 23
                                        ; lines of up to ~1400 chars each.
SEEKBACK    equ 4096                    ; 3.48: SeekSoft @@hard anchors the
                                        ; refill block SEEKBACK bytes below
                                        ; the target, so a backward walk
                                        ; (PgUp) crosses bBase once per ~4
                                        ; text pages instead of per row. The
                                        ; forward profile is untouched: PgDn's
                                        ; crossings ride @@empty (the lazy
                                        ; advance), which still re-anchors at
                                        ; the exact block end. Must stay < BUFSZ
                                        ; (bIdx = curPos - base is a word).
MAXCELLS    equ 6336                    ; 3.23: screen cell budget = scrRows
                                        ; * scrCols (132x48 exactly; 128x49,
                                        ; 100x60, 80x60 fit). svScr holds
                                        ; MAXCELLS*2 = 12672 bytes.
SCRBYTES    equ MAXCELLS*2
LBUFCAP     equ 254                     ; chars kept per line: the 256-byte
                                        ; slot is chars + NUL + the line's
                                        ; length byte at 255 (fix 66).
                                        ; (3.31: the LINEWID/HPOSMAX equates
                                        ; are gone - 3.23 made the geometry
                                        ; runtime; visCols and hWinMax are
                                        ; variables now, and hWinMax's own
                                        ; definition tells the whole story)
RSLOTS      equ 64                      ; STDIN scrollback slots: the NEAR
                                        ; fallback's size (3.17 fix: 96
                                        ; slots did not fit the 64K COM
                                        ; segment together with the 50-row
                                        ; buffers - the tail of the chain
                                        ; wrapped onto the code). 64 >= 2x
                                        ; the 23-row view. 3.76: the boot
                                        ; ring is sized by RingInit - the
                                        ; far ring beyond the 64K segment
                                        ; runs to 2048 slots (power of two);
                                        ; this near size only when the COM's
                                        ; block ends inside the first 64 KiB.
                                        ; File mode still uses vCache slots
                                        ; 0..linesVis-1 (ringN = LINES_VIS)
SLOTSZ      equ 256                     ; slot bytes: LBUFCAP chars + NUL
                                        ; + length byte; 256 keeps the
                                        ; AH-trick slot addressing alive
VPOSN       equ 64                      ; vPos entries (power-of-2 >= LINES_VIS)
ATTR_CONT   equ 1Fh
ATTR_HDR    equ 30h
ATTR_STAT   equ 30h
ATTR_SCRL   equ 19h
ATTR_THMB   equ 1Fh
ATTR_POP    equ 2Fh                     ; pop-ups: white letters on green
; Cell words: attribute in the high byte. Precomputed because SMART.INC's
; RENAMEKEYWORD hides the shl/shr OPERATORS on the 8086 build (fix 35).
A_CONT      equ ATTR_CONT*256
A_HDR       equ ATTR_HDR*256
A_STAT      equ ATTR_STAT*256
A_SCRL      equ ATTR_SCRL*256
A_THMB      equ ATTR_THMB*256
A_POP       equ ATTR_POP*256
HLP_W       equ 46                      ; help text width inside the borders
HLP_N       equ 20                      ; help lines (helpTab)
ABT_W       equ 36                      ; about text width inside the borders
ABT_N       equ 7                       ; about lines (aboutTab)
WWIN        equ HLP_W+2                 ; widest window incl. borders
HLP_H       equ HLP_N+4                 ; borders + one blank row top/bottom

;------------------------------------------------------------------------------
; BLKCP/BLKFIL - block copy (DS:SI -> ES:DI) / fill (AX -> ES:DI) with
; CX = byte count. The -3 build uses the 32-bit REP MOVS/STOS forms; the
; 8086 build the word forms. ECX zero-extended first: REP reads the full
; ECX, and a stale high word (real 386 real mode keeps whatever was
; there) would make it copy megabytes of garbage (fix 36). BLKFIL must
; ALSO widen the fill value - and to the DOUBLED cell, not to a zero-
; extended word: one STOSD writes TWO cells (the low word and the high
; word of EAX), so the fill value has to be AX*65536+AX. Loading AX only
; left the second cell of every pair to the stale high word - the 1.04
; 386 build painted the desktop as blue/black vertical stripes (fix 40,
; the "Loading ..." screenshot). PUSH AX/PUSH AX/POP EAX duplicates the
; cell word into both halves without touching any other register.
; FIX 154 (documentation, zero code change): BLKCP's count must be EVEN.
; The copy runs MOVSW/MOVSD and an odd CX would silently drop the tail
; byte. Every call site passes an even count (4000 for the page
; save/restore, the popup rows are (bp+2)*2, ringN*256 for the view
; buffer); CpyN is the any-count copy. Keep it in mind before reusing
; the macro anywhere else.
;------------------------------------------------------------------------------
BLKCP   macro
        if USE386
        movzx   ecx,cx
        shr     ecx,2                   ; 386: immediate shift counts
        rep     movsd
        else
        shr     cx,1
        rep     movsw
        endif
        endm

BLKFIL  macro
        if USE386
        push    ax,ax                   ; EAX = cell | cell<<16 (fix 40; 3.63:
        pop     eax                     ; the multi push - byte-identical)
        movzx   ecx,cx
        shr     ecx,2
        rep     stosd
        else
        shr     cx,1
        rep     stosw
        endif
        endm

;------------------------------------------------------------------------------
; ADD2 reg - reg += 2 where the flags are dead (3.09, smartpp P496). On the 8086
; "inc reg / inc reg" is 2 bytes and 4 clocks against 3 bytes and 4 clocks of
; "add reg,2" plus the immediate fetch (3 vs 2+2 on the prefetch-bound bus);
; the 386 keeps the single ADD (2 clocks against 4). INC leaves CF alone, so
; use it only where no later instruction reads the carry.
;------------------------------------------------------------------------------
ADD2    macro reg
        if USE386
        add reg,2
        else
        inc reg
        inc reg
        endif
        endm

;------------------------------------------------------------------------------
; SUB2 reg - reg -= 2 where the flags are dead (3.23: the ADD2 twin for
; the pointers that walk BACKWARD). On the 8086 "dec reg / dec reg" is
; 2 bytes against 4 of "sub reg,2" (the prefetch queue eats the
; difference); the 386 keeps the single SUB. DEC leaves CF alone, so
; only use it where no later instruction reads the carry.
;------------------------------------------------------------------------------
SUB2    macro reg
        if USE386
        sub reg,2
        else
        dec reg
        dec reg
        endif
        endm

;------------------------------------------------------------------------------
; SLOTPTR reg, base, slot - reg = base + slot*256: the 256-byte slots
; (fix 63) are addressed with the AH/AL trick (the 8086 has no shl ax,8):
; the slot index goes to AH, AL is cleared and one ADD does the rest.
; base is an offset expression (offset vCache); slot is the 8-bit slot
; source (vSlot, AL, BL, DL). Clobbers AX, destroys flags.
;------------------------------------------------------------------------------
SLOTPTR macro reg, base, slot
        mov ah,slot
        xor al,al                       ; AX = slot*256
        mov reg,base
        add reg,ax
        endm

;------------------------------------------------------------------------------
; VPSTORE reg - record the current line's start (curPos, 32-bit) in the
; vPos ring entry at byte offset reg (fix 64). Clobbers AX.
; 3.35: the -3 build loads/stores ONE dword (the pair walk is a 16-bit
; idiom); reg is BX/SI/DI - 16-bit addressing either way. Runs once per
; line in the GoLine/WalkMax/DoSearch walks and once per row in the cold
; fills, ~8 cycles less per call.
;------------------------------------------------------------------------------
VPSTORE macro reg
        if USE386
        mov eax,dword ptr curPos
        mov dword ptr vPos[reg],eax
        else
        mov ax,word ptr curPos
        mov word ptr vPos[reg],ax
        mov ax,word ptr curPos+2
        mov word ptr vPos[reg+2],ax
        endif
        endm

;------------------------------------------------------------------------------
; POS2CUR src, idx, hi [, lowfirst] - curPos = the dword ring entry at
; src+idx (a vPos slot or a cache slot), the 3.64 fold of the FOURTEEN
; hand-written fetch sites (FIFTEEN if USE386 blocks - GoLine's warm fetch
; lives in both CPU branches; the fix-124 family's last uncovered
; direction: SLOTPTR/VPSTORE write these rings, POS2CUR reads them). One
; native dword move on the 386; the 8086 pair. hi is the high-word scratch
; on the 8086: DX where the caller has it dead, AX where the macro must
; store the low word first and reuse AX for the high. IFIDNI picks that
; AX order; the optional lowfirst replays the two sites whose DX blocks
; ALSO stored the low word before loading the high (DrwDn1's top fetch,
; DrwCnt's self-heal) - every expansion then carries exactly the
; instructions its 3.63 block carried, in the same order (byte-identical).
; Clobbers AX (and hi when it is DX), flags dead.
;------------------------------------------------------------------------------
POS2CUR macro src, idx, hi, lowfirst
        if USE386
        mov eax,dword ptr src[idx]
        mov dword ptr curPos,eax
        else
        mov ax,word ptr src[idx]
        ifidni <hi>,<ax>
        mov word ptr curPos,ax          ; AX is the high scratch too:
        mov ax,word ptr src[idx+2]      ; store the low word FIRST
        mov word ptr curPos+2,ax
        else
        ifnb <lowfirst>
        mov word ptr curPos,ax          ; the site's own order: the low
        mov hi,word ptr src[idx+2]      ; word stores before the high
        mov word ptr curPos+2,hi        ; load (DrwDn1/DrwCnt)
        else
        mov hi,word ptr src[idx+2]
        mov word ptr curPos,ax
        mov word ptr curPos+2,hi
        endif
        endif
        endif
        endm

;------------------------------------------------------------------------------
; DROPBUF - 3.14: invalidate the reader's block after the DOS file pointer
; was moved behind its back (PrintFile's raw reads). bBase = 0FFFFFFFFh makes
; curPos < bBase for every real position, so the next SeekSoft takes @@hard
; (a real AH=42h seek) - with bBase=0/bLen=0 and curPos=0 it took @@empty,
; skipped the seek and the refill read at the old EOF.
;------------------------------------------------------------------------------
DROPBUF macro
        mov word ptr bBase,0FFFFh
        mov word ptr bBase+2,0FFFFh
        endm

;------------------------------------------------------------------------------
; SAVEPOS var / RESTPOS var - save the 32-bit curPos to var / restore it.
; The pattern was written out at five save and three restore sites
; (DrwUp1, DrwDn1, DrwCnt, ScrUp, CountLines); the macros emit exactly
; the instructions they replace (fix 124, the SLOTPTR/VPSTORE pattern
; of fix 74). Clobbers AX, flags dead. 3.35: -3 moves one dword
; through EAX (2 instructions); EAX is free at every site - the nearest
; 32-bit user is DrwBar's push/pop EBX, which rebuilds it from the
; stack, and RdLine's callers hold no live EAX across the call (its
; body's EBP/EDX dword work lives inside its own frame).
;------------------------------------------------------------------------------
SAVEPOS  macro var
        if USE386
        mov eax,dword ptr curPos
        mov dword ptr var,eax
        else
        mov ax,word ptr curPos
        mov word ptr var,ax
        mov ax,word ptr curPos+2
        mov word ptr var+2,ax
        endif
        endm

RESTPOS macro var
        if USE386
        mov eax,dword ptr var
        mov dword ptr curPos,eax
        else
        mov ax,word ptr var
        mov word ptr curPos,ax
        mov ax,word ptr var+2
        mov word ptr curPos+2,ax
        endif
        endm

;------------------------------------------------------------------------------
; 2.10 (fix 252): the 32-bit macro set. The line numbers (curLine,
; totLines, vcTop, bmLine) are DWORDs now; these macros keep the call
; sites as short as their 16-bit predecessors were and hold ALL the
; CPU divergence in one place - one native instruction on the 386,
; the exact carry/borrow pair on the 8086 (fix 243).
;------------------------------------------------------------------------------
; CLR32 var - a 32-bit zero store.
CLR32 macro var
        if USE386
        mov dword ptr var,0
        else
        mov word ptr var,0
        mov word ptr var+2,0
        endif
        endm

; CPY32 dst,src - 32-bit copy (mem to mem; neither can be a register:
; for reg pairs load both words directly).
CPY32 macro dst,src
        if USE386
        mov eax,dword ptr src
        mov dword ptr dst,eax
        else
        mov ax,word ptr src
        mov word ptr dst,ax
        mov ax,word ptr src+2
        mov word ptr dst+2,ax
        endif
        endm

; GET32 var,lo,hi - 32-bit load into the lo:hi register pair.
; Byte-identical to the inline pair on every build (no 386
; shortcut: a register pair is not one 32-bit register).
GET32 macro var,lo,hi
        mov lo,word ptr var
        mov hi,word ptr var+2
        endm

; SET32 var,lo,hi - 32-bit store of the lo:hi register pair.
; Byte-identical to the inline pair on every build.
SET32 macro var,lo,hi
        mov word ptr var,lo
        mov word ptr var+2,hi
        endm

; PopCorner - DI = popRow*rowLen + popCol*2, parked in popOff: the byte
; offset of a pop-up window's top-left corner (the fix-13 shift
; breakdown; the nine lines stood at PopUp and PopAsk - 3.10
; audit, fix 276 pass 4: one expansion, identical bytes). 3.23: the
; stride is the real rowLen (a MUL per popup - the shift chain assumed
; 160 bytes). DS must be the data segment (PopUp/PopAsk call it at
; entry, before any video switch).
PopCorner macro
        mov ax,popRow
        mul rowLen
        mov di,ax
        mov ax,popCol
        shl ax,1
        add di,ax
        mov popOff,di
        endm

; SaveBox [park] - save the region under a pop-up window into
; popSave: DX = rows, BP = the text width; SI becomes the video row
; cursor, DI the popSave cursor. popOff is read BEFORE DS switches
; to video - reading it after fetched the variable from the VIDEO
; page (the 1.04 regression), and AdvRow must not touch memory for
; the same reason. Park (PopAsk's fix 173): a register to push/pop
; around the loop - SI would eat it, and 2.00 painted the prompt
; row from CODE BYTES (garbage) once the loop was done.
SaveBox macro park
        ; 3.17 moved park's push BEFORE "mov si,popOff" (right idea) but
        ; kept the pop order: pushes park,ES,DS with pops DS,park made
        ; "pop park" restore the pushed ES VALUE (B800 - the video segment
        ; the last paint left in ES), so PopAsk drew its prompt row from
        ; DS:B800 (NUL bytes): the empty search box of the 3.18 report.
        ; 3.19: park is pushed LAST (stack top) and popped FIRST - pop
        ; park, pop ds - leaving ES pushed exactly as PopAsk's/PopUp's
        ; single exit "pop es" expects. Park is still saved before any
        ; use of SI as the video cursor (the 3.17 lesson stands).
        push es, ds                     ; ES stays pushed for the caller
        ifnb <park>
        push park                       ; parked LAST: popped FIRST
        endif
        mov si,popOff                   ; video cursor (park already saved)
        mov ax,rowLen           ; 3.30 FIX (THE "queda basura cuando se
        sub ax,4                ; cierra un popup" report, root cause):
                                ; the stride MUST be preloaded BEFORE the
                                ; DS switch - the 3.23 edit loaded it
                                ; AFTER `mov ds,vSeg` (AdvRow read
                                ; B800:rowLen = 0, the stride became
                                ; -4-2*BP and every popSave row received
                                ; a copy of video row 0). BUT 3.28's own
                                ; "fix" destroyed the preload again: the
                                ; two segment loads BELOW ran through AX
                                ; (`mov ax,vSeg` / `mov ax,ss`), so
                                ; AdvRow si,ax advanced SI by SS-2*BP -
                                ; the PSP SEGMENT VALUE, thousands of
                                ; bytes per row instead of rowLen-4-2*BP.
                                ; Row 1 of popSave got the box's real
                                ; row, rows 2+ got whatever sits at
                                ; B800:popOff+k*(SS-2*BP) (the other
                                ; video pages / holes), and RestBox then
                                ; painted that garbage over the
                                ; background when the popup closed - on
                                ; EVERY screen size, both builds. The
                                ; segment loads now go through CX: CX is
                                ; scratch here (the loop's first LEA
                                ; reloads it) and AX holds rowLen-4
                                ; across the whole loop (BLKCP is
                                ; CX-only, AdvRow reads AX).
        mov cx,vSeg
        mov ds,cx
        mov cx,ss
        mov es,cx
        mov di,offset popSave
        .repeat                 ; the copy loop: CX is freed by BLKCP
                lea cx,[bp+2]
                add cx,cx
                BLKCP
                AdvRow si,ax
                dec dx
        .untilz
        ifnb <park>
        pop park                        ; SI = prompt pointer again
        endif
        pop ds
        endm

; RestBox cnt[,inc] - restore a pop-up's saved region from
; popSave back to video (BP = width; DS = data, ES = video after
; the macro): the exact inverse of SaveBox. DX = the row count,
; set HERE - the originals set it between SI and the loop, and
; the position matters to nothing but the eye (1.04's lesson does
; not apply: DS is data until ES goes video). inc: the "+4" of
; PopUp's popLines+4 rides as its own ADD, byte-identical to the
; two original lines.
RestBox macro cnt,inc
        mov es,vSeg                     ; 3.34: the direct form - AX is dead
                                        ; after the old two-instruction load
                                        ; (BLKCP and AdvRow never read it),
                                        ; the same idiom the 12 other video
                                        ; loads already use, one byte less
        mov di,popOff
        mov si,offset popSave
        mov dx,cnt
        ifnb <inc>
        add dx,inc
        endif
        .repeat                         ; one row per pass (72)
                lea cx,[bp+2]
                add cx,cx               ; row size in bytes
                BLKCP                   ; widest copy of the build (36)
                AdvRow di               ; video dest: the full row stride
                                        ; (CX = rowLen-4-2*BP, the fix-188
                                        ; value PopAsk's reader needs).
                ; 3.28 FIX (the "ventanas que no restauran el fondo"
                ; report): NO extra source advance here. BLKCP is
                ; rep movsw - it advances SI AND DI by the copied row
                ; (2*BP+4 bytes), and popSave's rows are PACKED (the
                ; SaveBox walks only its VIDEO cursor SI; the popSave
                ; cursor DI is advanced by BLKCP alone). An earlier
                ; draft added `add si,cx` with CX = the video stride,
                ; mirroring SaveBox - but SaveBox advances the VIDEO
                ; cursor, not the buffer cursor: the extra add skipped
                ; past the saved rows, so restore rows 2+ read
                ; whatever follows popSave (vCache) and painted
                ; garbage over the background (F1: 1152 leftover
                ; cells, F10: 418, attribute ATTR_POP intact).
                dec dx
        .untilz
        endm

; BoxTop / BoxBot - a pop-up window's top (C9-CD...-BB) and bottom
; (C8-CD...-BC) borders; BP = the inner width, DI = the video
; cursor. BoxTop advances DI to the next row; BoxBot leaves it (the
; restore follows). AH carries ATTR_POP through the draw (fix 33)
; - PopAsk re-arms it per row before the border macros.
BoxTop macro
        mov ax,A_POP or 0C9h
        stosw
        mov al,0CDh
        mov cx,bp
        rep stosw
        mov al,0BBh
        stosw
        AdvRow di
        endm

BoxBot macro
        mov al,0C8h
        stosw
        mov al,0CDh
        mov cx,bp
        rep stosw
        mov al,0BCh
        stosw
        endm

; INC32 var / DEC32 var - 32-bit increment / decrement. Flags dead at
; every call site (they read the result through fresh loads).
INC32 macro var
        if USE386
        inc dword ptr var
        else
        add word ptr var,1
        adc word ptr var+2,0
        endif
        endm

DEC32 macro var
        if USE386
        dec dword ptr var
        else
        sub word ptr var,1
        sbb word ptr var+2,0
        endif
        endm

;------------------------------------------------------------------------------
; CLAMP32 lbl, k - DX:AX -= k, saturate at 0 (3.10 audit, fix 276: the
; five-line sequence stood at seven sites of Main). CF reports the
; saturated zero; lbl is the site's own continuation label, which stays
; on the line after the invocation. Touches AX/DX only.
;------------------------------------------------------------------------------
CLAMP32 macro lbl, k
        sub ax,k
        sbb dx,0
        jnc lbl
        xor ax,ax
        xor dx,dx
        endm

; NRM32 - shift DX:AX right until the high word is empty; SI = the
; shift count (fix 86's normalization, shared by ShowProg and the
; 8086 thumb/percent paths of fix 247). Clobbers SI, flags.
NRM32 macro
        xor si,si
        .while (dx)
                shr dx,1
                rcr ax,1
                inc si
        .endw
        endm

; SHRBY - shift DX:AX right by SI (the count NRM32 just produced).
; Clobbers CX, flags; SI survives.
SHRBY macro
        mov cx,si
        .while (cx)
                shr dx,1
                rcr ax,1
                dec cx
        .endw
        endm

; MOD32 var - DX = var mod BX (BX = the ring size, 23..46). The two-DIV
; remainder: divide the high word first (quotient fits AX, remainder <
; BX), then the low word with that remainder riding DX - the second DIV
; cannot #DE because its high half is < the divisor. The 386 build takes
; the native 32-bit DIV with BX zero-extended into EBX (the quotient
; var/EBX always fits 32 bits, so no #DE; the plain "div bx" form would
; demand the quotient in AX and #DE past line 23*64K - caught in the
; 2.10 listing review). Clobbers AX (DX), flags, EBX on the 386.
; (fix 245)
MOD32 macro var
        if USE386
        mov eax,dword ptr var
        xor edx,edx
        movzx ebx,bx
        div ebx                         ; EDX = var mod EBX (32-bit DIV)
        else
        mov ax,word ptr var+2
        xor dx,dx
        div bx                          ; AX = hi/BX, DX = hi mod BX
        mov ax,word ptr var
        div bx                          ; DX = the 32-bit remainder
        endif
        endm

; MODPAIR32 - DX = (DX:AX) mod BX for a pair already in registers (the
; DrwDn1 STDIN slot needs (curLine+22) mod 46, fix 245's wrap fix).
; Universal: the 386 EDX rebuild would cost what it saves.
MODPAIR32 macro
        push ax                         ; the low word waits
        mov ax,dx
        xor dx,dx
        div bx                          ; DX = hi mod BX (< BX)
        pop ax
        div bx                          ; DX = the 32-bit remainder
        endm

; MAPROW - target = BX * (DX:AX) / 22, EXACTLY, where BX = the clicked
; thumb row (0..22) and DX:AX = the travel (total - 23). The product
; needs up to 37 bits, so it is built as THREE words: row*TL = h1:l1,
; row*TH = m (m_hi:m_lo), P = m_hi+carry : m_lo+h1 : l1 - and the top
; word stays < 22 (P <= 22*travel < 22*2^32), so two DIV r16 steps
; never #DE and the 8086 build is the exact inverse of the thumb
; placement (fix 248). Clobbers AX BX CX DX BP DI, flags.
MAPROW macro
        if USE386
        ; 3.16: native 64/32 division - EAX = the travel, MUL ECX builds
        ; the full 64-bit row*travel product (<= 22*(2^32-1), fits
        ; EDX:EAX) and DIV ECX yields the EXACT quotient (it is <=
        ; travel <= 2^32-1, so no #DE). The 8086 three-word form below
        ; computes the same quotient the hard way. AX keeps the low
        ; word of EAX automatically; SHLD lifts the high word into DX
        ; (the stale remainder EDX held does not matter: only DX, the
        ; LOW word of EDX, is read).
        push dx,ax
        pop eax                         ; EAX = the travel (DX:AX)
        mov ecx,ebx                     ; ECX = the clicked row R
        mul ecx                         ; EDX:EAX = R*travel, unsigned
        movzx ecx,word ptr linesVis
        dec ecx                         ; / (linesVis-1)
        div ecx                         ; EAX = the exact target line
        shld edx,eax,16                 ; DX:AX = the target (AX is its
        else                            ; low word already)
        mov bp,bx                       ; BP = the clicked row R
        mov di,ax                       ; DI = travel low (TL)
        mov cx,dx                       ; CX = travel high (TH)
        mov ax,bx
        mul cx                          ; DX:AX = R*TH (DX <= 21: m_hi)
        push ax,dx                      ; m_lo, then m_hi (3.63: the multi
        mov ax,di                       ; push/pop - byte-identical to the
        mul bp                          ; singles)
        pop bx,cx                       ; BX = m_hi, CX = m_lo
        push ax                         ; l1 = P0 waits on the stack
        add cx,dx                       ; P1 = m_lo + h1 (CF = carry)
        adc bx,0                        ; P2 = m_hi + carry (< 22)
        mov dx,bx                       ; dividend P2:P1:P0
        mov ax,cx
        mov bx,linesVis
        dec bx                          ; / (linesVis-1)
        div bx                          ; AX = q1 (fits), DX = r1
        mov cx,ax                       ; park q1
        pop ax                          ; AX = P0
        div bx                          ; AX = q0
        mov dx,cx                       ; DX:AX = the exact target line
        endif
        endm

;------------------------------------------------------------------------------
; HEXROWS - compute hex row count = ceil(fileSize / 16). 2.10 (fix
; 246): the result is the 32-bit pair DX:AX and the 65.535-row cap is
; GONE - hex rows ride the same 32-bit curLine as the text view ((\n
; fileSize+15)/16 <= 2^28+1 rows for any DOS file, so nothing
; saturates and nothing wraps). The old AX-only contract would have
; truncated the row count of dumps over 1 MB. The row count is built
; as size>>4 PLUS one row when a partial row remains (size AND 15):
; the literal (size+15)>>4 form would wrap the 32-bit ADD for files
; over 0FFFFh*64K-16 bytes (4 GB-16) - the ceil form is exact for
; EVERY size the DOS seek can report. On the 8086 build CX is
; clobbered; on the 386+ build only EAX (AX) is. Replaces 4 duplicated
; copies of this computation (Main End, MousePoll, DrwBar, DrwSt).
;------------------------------------------------------------------------------
HEXROWS macro
        LOCAL hr_done
        if USE386
        mov     eax,dword ptr fileSize
        shr     eax,4                   ; size div 16
        mov     edx,dword ptr fileSize
        and     edx,15                  ; size mod 16
        jz      hr_done
        inc     eax                     ; +1: a partial row is still a row
hr_done:
        shld    edx,eax,16              ; DX:AX = the row count
        else
        mov     ax,word ptr fileSize
        mov     dx,word ptr fileSize+2
        shr     dx,1                    ; 4 pair steps: DX:AX = size >> 4
        rcr     ax,1
        shr     dx,1
        rcr     ax,1
        shr     dx,1
        rcr     ax,1
        shr     dx,1
        rcr     ax,1
        mov     cx,word ptr fileSize
        and     cx,15                   ; a partial row is still a row
        jz      hr_done
        add     ax,1
        adc     dx,0
hr_done:
        endif
        endm

;------------------------------------------------------------------------------
; 3.00: CMP32J hi, lo, var, jneL [, jeL] - compare the 32-bit pair
; (hi:lo, both registers) against the memory pair var, the way the
; five repositioning tests (Home, End hex, DrwUp1, DrwDn1, DrwCnt)
; each wrote by hand since fix 244. jneL is taken when the
; pairs differ; with jeL the equal case jumps there, without it the
; equal case falls through (Goto's "already there" path) and a
; half-equal pair takes jneL. Flags dead after.
;------------------------------------------------------------------------------
CMP32J  macro ahi, alo, bvar, jneL, jeL
        cmp ahi,word ptr bvar+2
        jne jneL
        cmp alo,word ptr bvar
        ifnb <jeL>
        je jeL
        else
        jne jneL
        endif
        endm

;------------------------------------------------------------------------------
; 3.00: ASKSEARCH prompt, back, kase - the shared body of the seven
; search prompts (F/S/\/^/'/v and their Ctrl twins): PopAsk the
; pattern, then arm srState and scan. An EMPTY prompt repaints
; nothing (fix 232's xor rides inside). The AL guard for the keys
; that need one stays at the call site (only some cases have it).
;------------------------------------------------------------------------------
ASKSEARCH macro prompt, back, kase
        mov si,offset prompt
        mov bl,back                     ; 3.09: the body is the AskSrch proc
        mov bh,kase                     ; (7 expansions of ~35 bytes -> 7 of 8)
        call AskSrch                    ; AL=1 only on a real reposition
        endm

;------------------------------------------------------------------------------
; SRCNAME reg - reg = offset fName, or offset sSTDIN for a pipe (fix 85).
; The four-line selector stood at Init, DrwHdr and ShowInfo (3.10 audit,
; fix 276: one expansion, identical bytes).
;------------------------------------------------------------------------------
SRCNAME macro reg
        mov reg,offset fName
        .if (!isFile)
                mov reg,offset sSTDIN
        .endif
        endm

;------------------------------------------------------------------------------
; Entry point (COM: CS=DS=ES=SS=PSP already; kept EXE-safe anyway)
;------------------------------------------------------------------------------
.startup
        push cs
        pop ds                          ; DS=CS for PSP access in any build
        push ds
        pop es                          ; ES=DS for string ops
        cld

if USE386
        ; fix 131 - CPU GUARD: this image's first 386-only instruction
        ; (Init's BLKFIL/BLKCP pop eax / movzx ecx) derails any lesser
        ; CPU - 0Fh is POP CS on an 8086 - so a pre-386 machine froze
        ; "al arrancar" with the chrome half-painted. The probe below
        ; uses ONLY 8086-safe instructions (pushf/popf), runs on any
        ; CPU and turns the freeze into a message. ~20 cycles, once.
        pushf
        pop cx                          ; CX = the flags we came in with
        mov ax,cx
        and ax,0FFFh                    ; try to CLEAR flag bits 12-15
        push ax
        popf                            ; (IOPL+NT)
        pushf
        pop ax
        test ax,0F000h
        jz @@ioplprobe                  ; cleared: 286 or better - probe on.
                                        ; STUCK SET is NOT proof of an 8086:
                                        ; it is also the PUSHF image a real
                                        ; 386+ returns in VIRTUAL-8086 mode
                                        ; (EMM386/JEMM386/Windows DOS boxes
                                        ; force bits 12-15 to 1 - the
                                        ; "requires a 386" report from QEMU,
                                        ; whose FreeDOS boots JEMM386). The
                                        ; 286-style shift probe tells the
                                        ; two apart (8086-safe only): a 286+
                                        ; masks CL to 5 bits, an 8086/186
                                        ; shifts the full count.
        mov ax,7000h                    ; any nonzero value
        mov cl,33                       ; 33 and 31 share the mask -> 1
        shr ax,cl                       ; 286+: 7000h >> 1 = 3800h
        cmp ax,3800h                    ; 8086/186: 33 shifts -> 0
        je @@cpusok                     ; masked: a 286+ in V86 - only a
        jmp @@oldcpu                    ; 386 can V86: RUN.
@@ioplprobe:
        or ax,7000h                     ; try to SET IOPL (12-13) AND NT
        push ax
        popf
        pushf
        pop ax
        push cx
        popf                            ; the caller's flags back (NT off:
        and ax,0F000h                   ; 3.21 FIX: compare ONLY bits 12-15.
        cmp ax,7000h                    ; PUSHF's image has BIT 1 set on
        je @@cpusok                     ; EVERY x86, so the old full
                                        ; "cmp ax,7000h" compared AX=7002h
                                        ; against 7000h and NEVER matched -
                                        ; not even on a real 386 in plain
                                        ; real mode: the build printed
                                        ; "requires a 386" everywhere. The
                                        ; V86 path still reaches the shift
                                        ; probe below (bug 8's QEMU).
                                        ; On a 286 only NT (4000h) sticks
                                        ; (the 286 forces bits 12-13 to 0 in
                                        ; real mode): 4000h != 7000h, refused.
@@oldcpu:                               ; fall-through IS the pre-386 path,
                                        ; the explicit JMP is gone)
        mov dx,offset s386
        mov ah,9
        int 21h
        mov ax,4C01h
        int 21h
@@cpusok:
endif

        call ParseCmd
        .if (carry?)
                call ShowHelp
                jmp @@quit
        .endif
        .if (!isFile)
                ; No filename: view STDIN only when piped/redirected.
                xor bx,bx
                mov ax,4400h            ; IOCTL: get device info
                int 21h
                jc @@dohelp
                testflag dl,7           ; BIT 7 (ISDEV): a device (CON, NUL...)
                jz @@dostdin            ; clear: a file or a pipe -> view STDIN
@@dohelp:       call ShowHelp
                jmp @@quit
@@dostdin:
        .endif
        call Init
        call Main
        call Done
@@quit:
.exit 0

;------------------------------------------------------------------------------
; KeyAvail - INLINE KEY POLL as a plain macro (fix 128: it was ASMC's
; .INLINE function feature - a PROTO with an asmcall body. The macro
; expands the same instructions at the same call sites: both builds
; stay byte-identical and the exotic PROTO form is gone. The .SWITCH
; dispatcher of fix 24 remains the one ASMC-specific construct).
; ZF=1 when the BIOS keyboard ring at 0040h is empty, ZF=0 when a key
; waits. 3.04: it also RETURNS what it looks at, without consuming the
; ring - AX = the key word the head points at, BX = the head offset -
; so the manual probes of WalkMax and DoSearch (each a push ds / load /
; pop ds prologue of its own) read the macro's results directly. The
; trailing pop ds does not touch the flags, so the result reaches the
; caller's .untilnz/.jnz directly (fixes 24/25/26). Clobbers AX BX.
; DS=0 since fix 151: the ring head/tail are reachable as
; 0:0041Ah/0:0041Ch - one byte and one cycle less per poll than loading
; DS=0040h (ReadKey stays on DS=0040h: it must dereference the head
; VALUE in BX against that segment).
;------------------------------------------------------------------------------
KeyAvail macro
        ; 3.55: DS=0040h form (same as ReadKey). Shorter displacements
        ; than the DS=0 / [bx+400h] encoding; one mental model for the
        ; whole keyboard path. ZF=1 empty, ZF=0 key waits; AX = key word
        ; at head (ASCII in AL, scan in AH), BX = head offset.
        push ds
        mov ax,40h
        mov ds,ax
        mov bx,ds:[001Ah]               ; head
        mov ax,[bx]                     ; key word (only meaningful if NZ)
        cmp bx,ds:[001Ch]               ; head == tail: empty
        pop ds
        endm

;------------------------------------------------------------------------------
; EatEsc - consume ONE key word from the BIOS ring head, BRANCHLESS
; (3.04): the abort ESC of WalkMax and CountFull (and DoSearch's key
; drain) shared hand-rolled head advances; this is the one form. The
; ring is 16 words at 0040h:001Eh..003Dh, so the next head is
; 001Eh + ((head - 001Eh + 2) AND 01Fh) - the AND wraps the 16-word
; ring with no branch and no CMP (ReadKey's cmp-003Eh form needs a
; wrap test and two jumps). Clobbers AX BX. DS=0 like KeyAvail
; (fix 151). Call it only when KeyAvail reported a key: it consumes
; whatever the head holds.
;------------------------------------------------------------------------------
EatEsc  macro
        ; 3.55: DS=0040h form (matches KeyAvail/ReadKey). Branchless
        ; advance of the 16-word ring at 0040:001E..003D.
        push ds
        mov ax,40h
        mov ds,ax
        mov bx,ds:[001Ah]               ; head (001Eh..003Dh)
        sub bx,001Eh-2                  ; head - 001Eh + 2: next slot
        and bx,01Fh                     ; wrap, no branch
        add bx,001Eh
        mov ds:[001Ah],bx
        pop ds
        endm

;------------------------------------------------------------------------------
; ParseCmd - parse the command tail at PSP:80h
;  CF=1 -> show help (-h, /?, unknown option)
;  else isFile=1 and fName=ASCIZ name, or isFile=0 for STDIN mode
;------------------------------------------------------------------------------
ParseCmd proc
        mov si,81h
        .while (byte ptr [si]==' ' || byte ptr [si]==9)
                inc si
        .endw
        mov al,[si]
        .if (al==0Dh)
                mov byte ptr isFile,0   ; no parameter: STDIN mode
                clc
                ret
        .endif
        .if (al=='-' || al=='/')
                stc                     ; -h, /? or any other option:
                ret                     ; help (fix 45: dead code dropped)
        .endif
        mov di,offset fName
        xor bh,bh                       ; BH = 0: unquoted, ' '/9 end the
        .if (al=='"')                   ; name; BH = 1: quoted, '"' does
                inc si                  ; (fix 123: one loop for both -
                inc bh                  ; LODSB reads either, and SI is
        .endif                          ; dead after the loop anyway)
        mov cx,64
        .while (cx)
                lodsb
                .break .if (al==0Dh)
                .if (bh)
                        .break .if (al=='"')
                .else
                        .break .if (al==' ' || al==9)
                .endif
                stosb
                dec cx
        .endw
        mov byte ptr [di],0
        mov byte ptr isFile,1
        clc
        ret
ParseCmd endp

;------------------------------------------------------------------------------
; StdinSpillStart - 3.78, phase 1 of the two-phase spill: NAME AND CREATE
; the temp file ONLY. The 3.77 design copied the pipe at the top of Init -
; a black screen for the whole copy (the report: it "va un poco lenta",
; and nothing shows). Now the create is the only DOS work before the
; chrome paints: one AH=3Ch, sub-millisecond, and the boot looks alive.
; The name is stamped with AH=2Ch's hundredths (two concurrent pipes
; rarely collide; a collision truncates - two 4VIEWs share one spill).
; On success hSpill holds the write handle and spillPend=1 tells the ring
; pick to arm the FILE geometry (ringN=LINES_VIS, the vCache clear) and
; Init's file block to run the COPY after the chrome paints. On failure
; (full disk, read-only CWD) spillPend stays 0 and the 3.76 ring takes
; over - never worse.
; Clobbers AX CX DX flags. ES untouched (Init wants DS=ES).
;------------------------------------------------------------------------------
StdinSpillStart proc
        mov ah,2Ch                        ; get time - CH:CL=hh:mm, DH:DL=ss:cc
        int 21h
        mov al,dl                         ; DL = hundredths 0..99
        aam                               ; AL = dl/10, AH = dl mod 10
        add ax,"00"                       ; two ASCII digits
        mov byte ptr sTmpNam[7],al        ; ones
        mov byte ptr sTmpNam[6],ah        ; tens
        mov byte ptr sTmpNam[5],"0"       ; hundreds: dl<100, "0" always
        xor cx,cx                         ; normal attributes
        mov dx,offset sTmpNam
        mov ah,3Ch                        ; create/truncate: a leftover from
        int 21h                           ; a crash must not leak INTO the view
        jc @@nofile                       ; full disk / read-only CWD
        mov hSpill,ax                     ; the write handle, parked for Copy
        mov spillPend,1                   ; the boot continues as a file boot
@@nofile:
        ret
StdinSpillStart endp

;------------------------------------------------------------------------------
; StdinSpillCopy - 3.78, phase 2: the deferred copy, run AFTER the static
; chrome is painted (blue window + blinking "Loading STDIN...") so the
; user sees the viewer while the pipe drains, not a black screen. The
; transfer is an ACCUMULATOR now: the fill loop packs bBuf full with
; repeated AH=3Fh reads before ONE AH=40h flush. Real DOS pipes (and
; DOSBox-X's) deliver short chunks - 512 bytes is typical - so the old
; read-1/write-1 loop paid two DOS calls per chunk; packing first cuts
; the writes to BUFSZ/chunk. The rest is the 3.77 epilogue: close the
; temp, reopen read-only, AX = the handle for Init's shared file tail
; ("mov hFile,ax"), spillDel=1, isFile=1, fName = the temp's name.
; ANY failure (read error, disk full, reopen) closes/unlinks the partial
; temp, REARMS the ring (the ring pick took the file arm because
; spillPend was set) and returns with isFile=0: Init's tail is skipped
; and the 3.76 streamed behavior takes over.
; Clobbers AX BX CX DX SI DI flags; ES untouched.
;------------------------------------------------------------------------------
StdinSpillCopy proc
        xor si,si                         ; SI = bytes pending in bBuf
@@blk:  mov cx,BUFSZ
        sub cx,si                         ; CX = free space in the buffer
        jz @@flush                        ; full: write it out
        mov ah,3Fh
        xor bx,bx                         ; STDIN
        mov dx,offset bBuf
        add dx,si                         ; the read lands in the free tail
        int 21h
        jc @@cfail                        ; reader error: drop the spill
        test ax,ax                        ; AX = 0: the pipe ended
        jz @@flush
        add si,ax                         ; pack (DOS keeps SI/CX/DX on 3Fh)
        cmp si,BUFSZ                      ; buffer full?
        jb @@blk
@@flush:
        test si,si                        ; EOF with nothing pending: done
        jz @@done
        xchg bx,hSpill                    ; BX = the temp (STDIN's 0 parked)
        mov cx,si                         ; write the whole packed block
        mov dx,offset bBuf
        mov ah,40h
        int 21h
        xchg bx,hSpill                    ; BX = 0 again for the next fill
        jc @@cfail                        ; disk full mid-copy
        cmp ax,si                         ; short write: treat as full
        jne @@cfail
        xor si,si                         ; buffer drained; refill from 0
        jmp @@blk
@@done:  ; --- close the temp, reopen it as the VIEW's file
        mov bx,hSpill
        mov ah,3Eh
        int 21h
        mov hSpill,0
        mov dx,offset sTmpNam
        mov ax,3D00h                      ; read-only, share-compat
        int 21h
        jnc @@rok
        mov dx,offset sTmpNam             ; vanished/unopenable: unlink (the
        mov ah,41h                        ; write handle is already closed -
        int 21h                           ; no double close) and rearm
        jmp @@rearm
@@rok:  push ds                          ; 3.78 FIX (the deferred-copy traps):
        pop es                           ; the 3.77 code ran at the top of
        mov hFile,ax                     ; Init where ES was still DS. Copy
        mov spillDel,1                   ; now runs after the chrome, whose
        mov byte ptr isFile,1            ; painters left ES=vSeg - the fName
        push si                          ; copy below stores through ES:DI,
        push di                          ; so re-earn ES=DS first. And the
        mov si,offset sTmpNam            ; copy loop ends on AL=0 (the NUL
        mov di,offset fName              ; test), killing the handle AX
@@dn:   lodsb                           ; carried for the tail's "mov
        stosb                            ; hFile,ax" - park the handle in
        test al,al                       ; hFile HERE and reload it after
        jnz @@dn                         ; the loop, before returning
        pop di
        pop si
        mov ax,hFile
        ret
@@cfail: ; --- the copy broke: close the partial temp, remove it
        mov bx,hSpill
        mov ah,3Eh
        int 21h
        mov hSpill,0
        mov dx,offset sTmpNam
        mov ah,41h
        int 21h                           ; best effort - it may be 0 bytes
@@rearm: ; --- the spill is gone: the 3.76 ring takes the scrollback
        mov spillPend,0                   ; honest state for the run
        call RingInit                     ; the ring pick took the FILE arm
        ret                               ; (spillPend was 1) - rearm it here
StdinSpillCopy endp

;------------------------------------------------------------------------------
; Init - zero state, save screen+cursor, set video, paint the static
; chrome FIRST (fix 30), then open the file, resolve its full path,
; count the lines ("Loading <full path>..." on the status bar) and
; start the mouse. 3.78: a STDIN boot creates its temp here (phase 1,
; before the chrome) and DRAINS THE PIPE in the file block below
; (phase 2, after the chrome) - the window is up while the copy runs.
;------------------------------------------------------------------------------
Init proc
        ; zero the whole state block in one pass (fix 18)
        push ds
        pop es
        mov di,offset zStart
        mov cx,offset zEnd - offset zStart
        xor ax,ax
        rep stosb
        ; 3.78: PHASE 1 of the STDIN spill - NAME AND CREATE the temp
        ; file only (see StdinSpillStart): one AH=3Ch, sub-millisecond,
        ; so the boot paints right away. The COPY is deferred to phase 2
        ; (StdinSpillCopy, in Init's file block): the 3.77 design copied
        ; at the top of Init and the user stared at a black screen for
        ; the whole pipe ("va un poco lenta") - now the chrome, the blue
        ; window and the blinking "Loading STDIN..." are up while the
        ; pipe drains. spillPend=1 steers the ring pick below into the
        ; FILE arm (ringN=LINES_VIS + the vCache clear) so a successful
        ; copy lands on a file-shaped state; a failed create leaves 0
        ; and the 3.76 ring arms as before - never worse. The call sits
        ; AFTER the REP STOSB clear (Start's writes - hSpill/spillPend -
        ; live past zEnd anyway) and BEFORE the ring pick, which reads
        ; spillPend to pick the geometry.
        .if (!isFile)
                call StdinSpillStart
        .endif
        ; vCache is the one bulk buffer whose zeros are load-bearing
        ; (fix 97): the EOF rows of short files, STDIN slots below the
        ; first fill and ring slots beyond a short pipe must paint as
        ; blank. The rest of the bulk data (fix 97) is write-before-
        ; read and lives past the image (fix 115), so the COM file
        ; carries none of it
        ; the merged view buffer (fix 85): file mode paints slots 0..22
        ; (the mod-48 view cache), STDIN turns the ring into its
        ; scrollback - near (all 64 vCache slots) or far (3.76)
        .if (isFile || spillPend)         ; 3.78: a pending spill boots as
                                          ; a file too - Copy finishes the
                                          ; flip after the chrome paints
                mov ringN,LINES_VIS     ; 3.17 FIX: the file-mode ring is the
                                        ; compile-time slot count, NOT the
                                        ; runtime view height: every slot
                                        ; wrap in DrwUp1 (LINES_VIS-1) and
                                        ; in DrwCnt/DrwDn1's cold fills
                                        ; (wrap at LINES_VIS*SLOTSZ) is the
                                        ; CONSTANT, so the discipline must
                                        ; be "line mod 48". With
                                        ; ringN=linesVis=23 at 80x25 the
                                        ; walk wrote past the ring (slots
                                        ; >= 23: wrong lines; past slot 25
                                        ; the wrapped offsets hit the code).
                                        ; ringN >= linesVis at every height,
                                        ; so RingPaint still covers the view;
                                        ; the vCache clear covers 48 slots.
                                        ; 3.76: the clear moved INSIDE the
                                        ; file branch - it is load-bearing
                                        ; only there (fix 97's EOF rows of
                                        ; short files paint from cleared
                                        ; slots; the STDIN ring's blank
                                        ; guarantee is RingPaint's totLines
                                        ; guard now, which the far ring -
                                        ; handed over UNCLEARED by DOS -
                                        ; needs anyway)
                mov di,offset vCache
                mov ah,byte ptr ringN
                xor al,al               ; CX = 48*256 (fix 119: the exact
                mov cx,ax               ; file-mode ring, no read below)
                xor ax,ax               ; AX = 0: the wide clear
                BLKFIL
        .else
                ; 3.78: this arm runs ONLY when StdinSpillStart failed -
                ; the temp could not be created (full disk, read-only
                ; CWD), so STDIN stays streamed and the 3.76 ring carries
                ; the scrollback: far (up to 2048 slots) or the near
                ; fallback (vCache's own paragraph, 64 slots). A copy
                ; that fails LATER rearms the ring itself (Copy's
                ; @@rearm), so this arm is create-failure only.
                call RingInit           ; sets ringN/ringMsk/ringSeg
        .endif
        ; 3.63 FIX (the "hex boot -> Alt+H -> the text view parses from a
        ; random offset" class): vPos AND vTag start ZEROED. 3.20 zeroed
        ; the tags only - and a tag of 0 is a TRUE match for line 0, so
        ; the first reader that validates slot 0 against line 0 fetched
        ; an UNNOTED vPos[0]: the RAM DOS leaves behind the image. Every
        ; such reader fires on the H toggle out of a binary's hex boot
        ; (LoadFirst never ran there): DrwCnt's self-heal anchored the
        ; cold fill on the junk (the view parsed from a random offset -
        ; blank or mid-file instead of BOF), and the fill re-noted the
        ; junk start under the valid tag 0, so Home could not heal it:
        ; the whole text session stayed on the junk anchor. vPos sits
        ; DIRECTLY below vTag (vTag = vPos+VPOSN*4), so ONE clear covers
        ; both rings: an unnoted slot is now stale for every line EXCEPT
        ; 0, and for line 0 the zeroed vPos IS the exact start (BOF).
        ; The GoLine warm scans are unaffected: tag 0 never beats their
        ; BOF sentinel (the cmp eax,edi / jbe skip), so no result moves.
        mov di,offset vPos
        mov cx,VPOSN*8
        xor ax,ax
        BLKFIL


        ; 3.73: typematic rate reprogramming removed entirely.
        ; Keyboard is left at the user's rate. Only the ^C flag
        ; and Break latch are managed (below).
        mov ax,3300h                  ; GET \^C flag: DL = state
        int 21h
        mov svBreak,dl
        mov ax,3301h                  ; SET \^C flag: DL = 0 = off
        xor dl,dl
        int 21h

        ; validate the video mode (BIOS data 0040:0049) and pick the
        ; video segment in the same pass: B000h for mono (mode 7),
        ; B800h otherwise (declared so, never touched elsewhere)
        push es
        mov ax,0040h
        mov es,ax
        mov bl,es:[49h]
        mov svMode,bl                  ; the mode at entry (fix 71)
        mov al,es:[4Ah]                ; 3.23: columns from the BIOS data
        cmp al,80                      ; 3.59 FIX: the 3.23 clamp was a
        jb @@cols80                    ; SIGNED .if (fix 93's class) - a
        cmp al,132                     ; 128..132-column VESA text mode read
        jbe @@colsok                   ; as a negative byte and took the
@@cols80:                              ; "< 80" arm, shrinking the
        mov al,80                      ; documented wide modes to 80; raw
@@colsok:                              ; unsigned compares keep the exact
        mov scrCols,al                 ; 80..132 sanity window. 3.64: the
                                       ; below-80 arm and the past-132 arm
                                       ; share ONE "mov al,80" - the
                                       ; duplicate store and its jmp are gone
        mov al,es:[84h]                ; rows-1 (0 = 25-line, common on CGA)
        inc al
        cmp al,25                      ; 3.59: the same raw unsigned idiom
        jb @@rows25                    ; as the columns clamp - the SIGNED
        cmp al,60                      ; .if here was provably safe (61..127
        jbe @@rowsok                   ; is a positive byte past 60, 128..255
@@rows25:                              ; reads negative below 25), so this
        mov al,25                      ; one is uniformity, not a fix: one
@@rowsok:                              ; idiom for both geometry clamps
        mov scrRows,al                 ; (3.64: the same one-arm merge)
        .if (bl!=2 && bl!=3 && bl!=7)  ; not an 80-col text mode
                mov ax,0003h
                int 10h
                mov bl,3
                mov svForced,1
                mov scrRows,25
                mov scrCols,80         ; 3.23: the forced mode 3 is 80x25
        .endif
        .if (bl==7)
                mov word ptr vSeg,0B000h
        .endif
        pop es
        ; 3.17: runtime content height = total rows - 2 (title + status)
        ; clamped to 2..LINES_VIS (min 2 so linesVis-1 is never 0 for
        ; MAPROW/DrwBar DIV). Then refresh ringN for file mode.
        mov al,scrRows
        sub al,2
        .if (al < 2)
                mov al,2
        .elseif (al > LINES_VIS)
                mov al,LINES_VIS
        .endif
        movzx ax,al                     ; 3.66: SMART.INC (was xor ah,ah)
        mov linesVis,ax                 ; 3.17 FIX: no ring refresh here -
                                        ; ringN stays LINES_VIS in file mode
        ; 3.23: derived geometry for variable-width modes - the row
        ; stride (scrCols*2 bytes), the painted content width (the
        ; borders eat columns 0 and scrCols-2, the scrollbar column
        ; scrCols-2 belongs to DrwBar, so the text paints scrCols-3
        ; cells) and the horizontal-window clamp. Then the cell budget:
        ; svScr holds MAXCELLS cells, so rows give way on a wide screen
        ; (132 cols: at most 48 rows; 80 cols: the 60-row clamp still
        ; dominates). 3.41: ONE scrCols load feeds all three derived
        ; values - the width parks in CX across the block (the three
        ; 3.25 loads were two memory reads more); BX is free here (the
        ; blink call below re-arms it, the mode byte rides BL above).
        movzx   ax, byte ptr scrCols    ; 3.25 (P29): SMART.INC - native on
                                        ; the 386; the 8086 keeps a same-size
                                        ; mov/xor pair (3.62: xor/mov order
                                        ; becomes mov/xor)
        mov cx,ax                       ; CX = the width (the DIV divisor)
        shl ax,1
        mov rowLen,ax                   ; rowLen = scrCols*2
        mov ax,cx
        sub ax,3
        mov visCols,ax                  ; visCols = scrCols-3
        mov ax,LBUFCAP
        sub ax,visCols
        mov hWinMax,ax                  ; hWinMax = LBUFCAP-visCols
        mov ax,MAXCELLS
        xor dx,dx
        div cx                          ; AX = rows the budget allows
        mov cl,scrRows
        cmp cl,al
        jbe @@nocap
        mov scrRows,al                  ; wide screen: rows give way
@@nocap:
        ; blink ON (fix 70): the loading "..." carries attribute bit 7,
        ; which only blinks while the BIOS blink state is enabled - a
        ; previous program may have switched to "bright backgrounds"
        ; (INT 10h AX=1003h/BL=0), which turns B0h into a steady bright
        ; cyan. AX=1003h BX=0001h re-enables it on EGA/VGA; the PC/XT
        ; BIOSes range-check AH and IRET on 10h+, so it is a no-op on
        ; CGA/MDA machines (where nothing could have disabled it).
        mov ax,1003h                    ; AH=10h AL=03h: intensity/blink
        mov bx,0001h                    ; BL=1: blink ON (fix 111; 1103h was
        int 10h                         ; "set block specifier")

        ; save cursor (shape, position, page) and the whole text screen
        ; BEFORE anything is painted, so Done can put it all back (fix 22)
        mov ah,0Fh
        int 10h                         ; AL=mode, BH=active page
        mov svPage,bh
        mov ah,03h
        int 10h                         ; CX=shape, DX=position
        mov svShape,cx
        mov svCurs,dx
        ; 3.22 FIX (the "al salir el buffer de pantalla se corrompe"
        ; report): the page size is computed BEFORE DS switches to the
        ; video segment. The 3.17 edit put "mov al,scrRows" AFTER
        ; "mov ds,vSeg", so the fetch rode DS=B800 - VIDEO RAM: the
        ; emulator's clean page returned 0 -> CX=0 -> "rep movsw"
        ; copied NOTHING and svScr kept the RAM DOS leaves behind the
        ; image (masked by the zeroed test video: source and
        ; destination were both zero, so the no-op restore looked
        ; byte-exact); real DOS returned leftover video junk as the
        ; row count and the save ran short (or swept svScr+ with a
        ; junk-sized length). Done then restored that unsaved junk
        ; over the user's shell screen at exit. scrRows is read while
        ; DS is still the data segment; the product parks in CX.
        movzx cx,byte ptr scrRows       ; 3.63: SMART.INC - native on the
                                        ; 386, mov cl/xor ch on the 8086
                                        ; (the 3.62 sweep's AX-only regex
                                        ; missed the BX/CX destinations)
        mov ax,rowLen                   ; 3.23: the stride is variable now
        mul cx                          ; AX = scrRows*rowLen (DX dead: svCurs
        mov cx,ax                       ; is already saved)
        push ds
        mov ds,vSeg                     ; 3.34: the direct form - AX is dead
        xor si,si                       ; after the load (the BLKCP below
        mov di,offset svScr             ; never reads it), -1 byte
        BLKCP                           ; video page -> svScr (CX bytes)
        pop ds

        ; hide cursor before the (possibly long) load
        mov ah,1
        mov cx,2000h
        int 10h

        ; static chrome first (fix 30): title, desktop, frame, scrollbar
        call DrwHdr
        call DrwClr
        call DrwFrm
        call DrwBar
        SRCNAME si
        call StatLoad                   ; "Loading <name>..." right away

        .if (isFile)
                ; 3.00: LFN PROBE (AX=71A0h) on the file's own drive.
                ; The volume serves the 71xx API when the call succeeds
                ; and BX bit 14 ("supports DOS long filename functions")
                ; is set; CF or AX=7100h leaves the classic 8.3 path
                ; armed. The root string is built from fName's "X:" or,
                ; when relative, from the current drive (AH=19h).
                mov al,fName[1]
                .if (al==':')
                        mov al,fName[0]
                .else
                        mov ah,19h              ; current drive (0=A)
                        int 21h
                        add al,'A'
                .endif
                mov sRoot,al
                push ds
                pop es                          ; ES=DS: tBuf is data
                mov ax,71A0h                    ; get volume information
                mov dx,offset sRoot
                mov di,offset tBuf              ; 32-byte fs-name buffer
                mov cx,32
                stc                             ; CF stale on some DOSes
                int 21h
                mov lfnAvail,0
                jc @@nolf
                test bx,4000h                   ; bit 14: LFN functions
                jz @@nolf
                mov lfnAvail,1
@@nolf:
                ; open: LFN AX=716Ch when probed, classic AH=3D00h
                ; otherwise - and on AX=7100h (unsupported) from the
                ; LFN call itself. Any OTHER LFN error is a real error.
                .if (lfnAvail)
                        mov ax,716Ch            ; create/open, long name
                        xor bx,bx               ; read-only, share compat
                        xor cx,cx               ; no attributes
                        mov dx,0001h            ; action: open existing
                        mov si,offset fName
                        xor di,di               ; no alias hint
                        stc
                        int 21h
                        jnc @@opened
                        cmp ax,7100h
                        je @@fb
                        jmp @@operr
                .endif
@@fb:           mov dx,offset fName
                mov ax,3D00h
                int 21h
                jnc @@opened
@@operr:        call Done       ; restore the user's screen
                mov dx,offset sErr
                mov ah,9
                int 21h
                mov ax,4C01h
                int 21h
        .elseif (spillPend)
                ; 3.78: PHASE 2 - the pipe drains HERE, after the chrome
                ; painted (blue window, no text rows yet: the report's
                ; request). Copy returns AX = the reopened handle and
                ; isFile=1 on success; on failure it rearms the ring and
                ; leaves isFile=0, so the tail below is skipped and the
                ; session continues as the honest 3.76 stream view.
                call StdinSpillCopy
        .endif
        .if (isFile)                    ; 3.78: the shared FILE tail - the
                                        ; named-file arm falls through with
                                        ; AX = the open handle, the spill
                                        ; arm with AX = the reopened handle;
                                        ; the ring path leaves isFile 0 and
                                        ; skips all of it
@@opened:       mov hFile,ax
                ; size the file with one seek-to-EOF and rewind to BOF
                ; (the fresh-open state has bBase=0 and a zero DOS
                ; pointer: the invariant holds, FillBuf reads from 0).
                ; 3.00: fileSize (ex-progSize) STAYS set - it is the position bar's
                ; denominator now, not a load-pass flag (the bar tracks
                ; real reading; there is no pre-scan to measure any more)
                mov bx,ax
                xor cx,cx
                xor dx,dx
                mov ax,4202h
                int 21h
                SET32 fileSize,ax,dx
                xor cx,cx
                xor dx,dx
                mov ax,4200h
                int 21h
                call FullPath           ; fName = fully qualified path
                call DrwHdr             ; title now shows the full path
                mov si,offset fName
                call StatLoad           ; "Loading <full path>..." (30)
                call DetectBinary
                .if (binFile)           ; 3.59 LOAD: hexMode BEFORE the
                        mov hexMode,1   ; capture. HexDraw seeks per row
                .else                   ; and reads NONE of the slots/
                call LoadFirst          ; totLines the text capture fills,
                .endif                  ; so a binary boot SKIPS LoadFirst:
                                        ; parsing "lines" of binary data
                                        ; here could eat the WHOLE file (a
                                        ; blob without a 0Ah..0Dh byte
                                        ; drives the consume-only scanner
                                        ; through every byte at ~24 cycles
                                        ; per 8086 byte) - dead work: the
                                        ; first hex Draw seeks per row and
                                        ; the H toggle already resets
                                        ; vcValid/curLine/curPos/cCnt, so
                                        ; the text view re-derives itself
                                        ; from scratch. 3.00: capture view
                                        ; #1 ONLY - the whole-file line
                                        ; scan is gone, lines are
                                        ; discovered on demand from here on
        .endif

        ; mouse: INT 33h is called only when a driver hooked it (3.14). On
        ; plain DOS the vector is 0000:0000 or an IRET stub - calling it
        ; jumped to 0000:0000 and hung the machine.
        mov ax,3533h
        int 21h                         ; ES:BX = the INT 33h vector
        mov ax,es
        or ax,bx
        jz @@nomse                      ; null vector: no driver
        cmp byte ptr es:[bx],0CFh
        je @@nomse                      ; IRET stub: no driver either
        xor ax,ax
        int 33h
        .if (ax)
                mov mPres,1
                mov ax,1
                int 33h
        .endif
@@nomse:
        push ds
        pop es                          ; ES=DS, as before this check
        ret
Init endp

;------------------------------------------------------------------------------
; CpyN - copy CX bytes DS:SI -> ES:DI, any count, with the widest string
; ops of the build (MOVSD on 386+, MOVSW on 8086). Clobbers AX CX.
;------------------------------------------------------------------------------
CpyN proc
        if USE386
        push cx
        shr cx,2
        movzx ecx,cx            ; REP reads ECX: no stale high word (36)
        rep movsd
        pop cx
        and cx,3
        rep movsb               ; the 0-3 trailing bytes
        else
        shr cx,1
        rep movsw
        jnc @F
        movsb                   ; odd length: the last byte
@@:
        endif
        ret
CpyN endp

;------------------------------------------------------------------------------
; FullPath - replace fName with the fully qualified path (INT 21h AH=60h
; Truename, DOS 3+). Keeps the name as typed when DOS rejects the call
; (DOS 2.x) or the expansion does not fit the 64-char fName. The result
; is located with REPNE SCASB and copied with the widest MOVSW/MOVSD of
; the build - about twice the 1.03 byte loop on an 8086 (fix 38).
; FIX 51: Truename needs AL=00h; 1.05 called it with AL holding the low
; byte of the just-opened file handle, so DOS answered "invalid function"
; every time and the title NEVER showed the full path. AX=6000h.
;------------------------------------------------------------------------------
FullPath proc
        push ds
        pop es                          ; ES=DS: tBuf is a data buffer (the
                                        ; chrome procs leave ES=vSeg!).
        mov si,offset fName
        mov di,offset tBuf
        .if (lfnAvail)                  ; 3.00: the LONG canonical name
                mov ax,7160h            ; first (CL=02h): the title shows
                mov cl,2                ; the real long path on LFN
                xor ch,ch               ; volumes. Only AX=7100h (not
                stc                     ; supported) falls back to the
                int 21h                 ; classic call - any other error
                jnc @@tnok              ; keeps the name as typed
                cmp ax,7100h
                jne @@keep
        .endif
        mov ax,6000h                    ; Truename with AL=00h (fix 51:
        int 21h                         ; mov ah,60h kept the handle's
        jc @@keep                       ; low byte in AL and always failed)
@@tnok:
        mov di,offset tBuf
        mov cx,128                      ; scan the whole scratch buffer
        xor al,al
        repne scasb                     ; DI = one past the NUL
        jne @@keep                      ; no NUL: keep the name as typed
        mov cx,di
        sub cx,offset tBuf+1            ; CX = path length
        cmp cx,64                       ; fName holds 64 chars + NUL:
        ja @@keep                       ; UNSIGNED (fix 140). FIX 152: the
                                        ; 1.25 "ja @@okl" was inverted - it
                                        ; aimed the >64-char paths AT the
                                        ; copy, so CX up to 128 overran
                                        ; fName into lBuf and DrwHdr's
                                        ; "mov cx,160 / sub cx,di" pad
                                        ; computed a NEGATIVE count whose
                                        ; shr/rep stosw swept the whole
                                        ; video segment the moment Init
                                        ; repainted the title after this
                                        ; call; the <=64 paths copied a
                                        ; fixed 64 bytes that only worked
                                        ; thanks to the embedded NUL.
                                        ; Too long: keep the name as typed
                                        ; (the documented 1.01 behavior),
                                        ; 3 bytes less
        .if (cx)                        ; zero length: keep as typed
                mov si,offset tBuf
                mov di,offset fName
                call CpyN
                mov byte ptr [di],0
        .endif
@@keep: ret
FullPath endp

;------------------------------------------------------------------------------
; StatLoad - status bar: "Loading <SI>..." while the file is loaded.
; DS:SI = ASCIZ middle string (fName or sSTDIN). The trailing "..."
; is repainted with the blink bit set (fix 70): the pre-scan of a big
; file can take seconds, and a blinking marker says "busy, not hung".
;------------------------------------------------------------------------------
StatLoad proc
        push ds
        pop es                          ; ES=DS: stBuf is a data buffer
        mov di,offset stBuf
        push si
        mov si,offset sLoad
        call Cpy
        pop si
        call Cpy
        .if (di > offset stBuf+46)     ; fix 170: clamp the name tighter
                mov di,offset stBuf+46 ; (46 = 8 "Loading " + 38 name) to
        .endif                        ; leave room for "L:NNNNN" at cols 50..56
        mov ax,di
        sub ax,offset stBuf            ; AX = the "..." char offset in
        push ax                         ; stBuf (fix 139: 1.22 pushed the
        mov si,offset sDots             ; ABSOLUTE di and re-added stBuf
        call Cpy                        ; on both uses - SI landed inside
        call PaintStat                  ; bBuf and the .while scanned the
        pop ax                          ; stale file block for ~33 KB while
        mov si,offset stBuf            ; whole video page for the entire
        add si,ax                       ; load: the reported second-launch
        shl ax,1                       ; hang, both builds. Now the dots
        mov es,vSeg
        ; 3.17: status row = linesVis+1
        push ax
        mov ax,linesVis
        inc ax                          ; the status row = linesVis+1
        mov cx,rowLen
        mul cx
        ADD2 ax                         ; 3.32: the ADD2 macro (was a
        mov di,ax                       ; hand-rolled if/else - same bytes;
                                        ; the inc ax ABOVE the mul stays -
                                        ; it is the row, not a +2)
        pop ax
        add di,ax                       ; + dots offset
        mov ah,ATTR_STAT or 80h        ; blink bit set
        .while (byte ptr [si])
                lodsb
                stosw
        .endw
        ret
StatLoad endp

;------------------------------------------------------------------------------
; ShowProg - progress bar (fix 86): 20 cells on columns 58..77 of the
; status bar, filled = curPos*20/fileSize. fileSize and curPos are
; normalized by the same right shift first (size>>SI, pos>>SI), so the
; 16-bit MUL/DIV cannot overflow at any file size up to 4 GiB-1 and
; the quotient still lands in 0..20 (curPos past a rescaled fileSize
; is clamped to the SHIFTED size AFTER the shift - one unsigned
; compare, curPos stays read-only, fix 167: 1.32's pre-shift clamp
; shifted its own sub result on the keep path and the repaint swept
; the video segment). 3.00: fileSize (ex-progSize) STAYS set for the whole run (the
; pre-scan is gone), so the bar is the position gauge - painted by
; every FillBuf refill, one repaint per 12 KiB block (118's per-block
; gauge: 32 repaints on a 385 KB file since 3.23's BUFSZ), ~80 cycles
; each on an 8086; DrwSt no
; longer calls it (the key hints own the status bar's tail) and the
; filled-cell count (barCells, 164) retires with the completion hold.
; fileSize = 0 (STDIN) exits at once. Everything is in the uses list
; or saved explicitly: the FillBuf callers hold SI/DI live.
;------------------------------------------------------------------------------
;------------------------------------------------------------------------------
; ShowLive REMOVED in 3.06: the running line-count gauge now lives in the
; REAL status field (DrwSt's "Line N/?") - the 3.05 separate "L:NNNNN?"
; field at columns 48..56 of row 25 clashed with sKey's hint glyphs
; (the arrow/PgUp/PgDn keys sit around cols 33-42, so col 48 fell on the
; "PgDn F1=Help" text). CountFull's @@refill now mirrors DI:BP into
; curLine and calls DrwSt directly - one painter, one field, the count
; where the user expects it. cntLive is gone too (curLine carries the
; count). liveLast removed in 3.12 (status freeze past 64K).
;------------------------------------------------------------------------------
ShowProg proc uses ax bx cx dx si di
        .if (mPres)
                mov ax,2
                int 33h                 ; 3.43: hide the pointer - the 40
        .endif                          ; bar cells paint under a visible
                                        ; sprite during walks (End/Goto/
                                        ; search), same trail class as
                                        ; DrwUp1/DrwDn1
        mov ax,word ptr fileSize
        or ax,word ptr fileSize+2
        jz @@done
        push es
        ; 3.24 (the "0 a 100 de golpe" report): THE GAUGE SEMANTICS. The
        ; old bar was curPos/fileSize - "how much has been READ". At
        ; boot that lied: one refill of a small file reaches EOF and
        ; 20/20 cells painted while the VIEW sat on line 1. Now:
        ;   - a walk running (scanning=1): the READ gauge, curPos /
        ;     fileSize, live per refill (End/Goto/search keep their
        ;     progress bar);
        ;   - no walk: the LOADED gauge, rdHi/fileSize. 3.31 FIX of
        ;     this stale bullet: it promised the VIEW gauge
        ;     (curLine/totLines - "the scrollbar thumb's ratio"), but
        ;     3.27 redefined the idle gauge as the LOAD progress: it
        ;     never regresses when the view seeks backward, and a read
        ;     that hit EOF pins it at 100% while you scroll (rdHi's
        ;     own data comment is the final word; the code below is
        ;     3.27-correct and unchanged);
        ;   - boot before any read: rdHi=0, the rail paints empty.
        .if (scanning)
                CPY32 barNum,curPos
        .else
                CPY32 barNum,rdHi
        .endif
        CPY32 barDen,fileSize           ; 3.33: the denominator is fileSize
                                        ; in BOTH branches - the two CPY32
                                        ; pairs were identical copies; one
                                        ; store less per refill (ShowProg
                                        ; runs on every FillBuf during a
                                        ; walk, ~24 times on a 768 KB file).
                                        ; The @@calc marker went with the
                                        ; jmp: nothing targets it now
        if USE386
        ; 3.13: native 32-bit path - avoids NRM32 variable shift loop
        ; (up to 16 iterations on >64K files). One MUL+DIV r32, exact
        ; for any size, ~same cost as the 16-bit form on a 386 and far
        ; cheaper when the shift count is large.
        mov eax,dword ptr barNum
        mov ebx,dword ptr barDen
        cmp eax,ebx
        jbe @@nok3
        mov eax,ebx                    ; clamp pos to size
@@nok3: mov ecx,20
        mul ecx                        ; EDX:EAX = pos*20
        div ebx                        ; EAX = cells 0..20 (no #DE: ebx>0)
        else
        GET32 barDen,ax,dx
        NRM32                           ; AX live: DX:AX = the denominator
        mov bx,ax                      ; word is empty: BX = size>>si,
                                       ; never zero here
        mov dx,word ptr barNum+2        ; the numerator by the same shift
        mov ax,word ptr barNum
        SHRBY                           ; AX = pos >> si
        cmp ax,bx                      ; pos can sit PAST the size
        jbe @@nok                      ; (a refill past EOF): clamp the
        mov ax,bx                      ; SHIFTED copy to the shifted
@@nok:                                 ; size (167): min(a,b)>>s =
                                       ; min(a>>s,b>>s), so the quotient
                                       ; is untouched for pos <= size
                                       ; and exactly 20 past it
        mov si,20
        mul si                         ; DX:AX = pos16*20
        div bx                         ; AX = filled cells, 0..20
        endif
        mov si,ax                      ; 3.26: paint ALWAYS. The 3.00b
        mov es,vSeg                    ; barCells skip is broken by the
                                       ; full-row pad: PaintStat pads the
                                       ; status row TO ITS END before
                                       ; this call in DrwSt's tail, so a
                                       ; paint with an UNCHANGED cell
                                       ; count skipped the repaint and
                                       ; left the wiped (space) cells -
                                       ; the rail vanished on the second
                                       ; boot repaint. The skip replaced
                                       ; 20 STOSW with 1 compare; with
                                       ; the count-walk throttled to
                                       ; every 4th block the always-paint
                                       ; cost is nothing next to the text
                                       ; build of one DrwSt
        ; 3.17: status row = linesVis+1; 3.23: the bar's 20 cells sit at
        ; columns scrCols-22..scrCols-3 (58..77 on an 80-column screen)
        mov ax,linesVis
        inc ax
        mov cx,rowLen
        mul cx
        ADD2 ax                 ; 3.23: +2 cell offset (P480/P496)
        mov di,ax
        movzx   bx, byte ptr scrCols    ; 3.25 (P29) - 3.63: SMART.INC, the
                                        ; 8086 emits mov bl/xor bh (5 bytes
                                        ; either way, flags dead after)
        sub bx,22
        shl bx,1
        add di,bx
        mov cx,si                      ; 3.25 FIX (the "always 100" bar):
                                       ; the 3.23 position math reloads
                                       ; CX with rowLen for the MUL - the
                                       ; FILLED stosw below then ran with
                                       ; CX=rowLen (160!) instead of the
                                       ; cell count: 160 filled cells
                                       ; painted the gauge FULL on every
                                       ; repaint and spilled 320 bytes
                                       ; into video page 1. SI keeps the
                                       ; count across the math: reload CX
        mov ax,A_STAT or 0DBh          ; the filled part first
        rep stosw                      ; (CX=0: a no-op)
        mov cx,20
        sub cx,si
        mov ax,A_STAT or 0B0h          ; the empty rail
        rep stosw
        pop es
@@done: .if (mPres)
                mov ax,1
                int 33h                 ; 3.43: sprite back (the early
        .endif                          ; fileSize=0 exit pairs too)
        ret
ShowProg endp

;------------------------------------------------------------------------------
; SeekSoft - re-anchor the buffered reader at curPos WITHOUT touching DOS
; when curPos still lies inside the buffered 12 KiB block (118; 3.23
; shrank it to BUFSZ): only bIdx is
; rewound and the block is reused (fix 48). This is the hot path of
; Up/PgUp/repaints: 1.05 called the real Seek per line, which zeroed bLen
; and forced RdLine to refill 16 KiB - one PgUp inside a block made 23
; DOS seeks plus up to 23*16 KiB = 368 KiB of useless re-reading. The
; unget slot is cleared: its byte always sits at curPos and is re-read
; from the buffer, so the bIdx/cursor invariant stays exact. Three cases:
;   - inside the block: bIdx = curPos-bBase, no DOS call at all;
;   - exactly at the block end: advance bBase by bLen (the DOS pointer
;     is at bBase+bLen), then empty the block (bLen=0/bIdx=0) for a
;     forward refill. 3.01: the advance was missing - bBase stayed
;     at the old value while the DOS pointer was bLen bytes ahead,
;     breaking the invariant and freezing scrolling at 32 KiB;
;   - outside: the real seek (INT 21h AH=42h) - the old Seek proc, folded
;     here in fix 117 (its only caller left was the jmp below; it repeated
;     the hFull=0 SeekSoft's entry had already done, and its CX clobber
;     was what forced Main's PgUp to push/pop around every ScrUp). CX
;     survives the DOS call now, so NO caller of this proc clobbers CX.
;     3.48: @@hard also calls FillBuf (the materialization) - BX joins
;     the clobber set (it was already dead: the old code loaded hFile
;     into it), DI/SI/BP stay preserved (ScrUp's @@moved scan-window
;     notes run after the SeekSoft and ride DI).
; Clobbers AX DX BX. Flags dead.
;------------------------------------------------------------------------------
SeekSoft proc
        .if (!isFile)
                ret
        .endif
        mov hFull,0
        if USE386
        mov eax,dword ptr curPos        ; 3.37: the in-block test as ONE
        sub eax,dword ptr bBase         ; 32-bit compare - 2 loads vs 4,
        jc @@hard                       ; no test/jnz pair: the jae below
        movzx edx,word ptr bLen         ; covers "past 64 KiB" too (bLen
        cmp eax,edx                     ; <= 12288, so any difference
        je @@empty                      ; above it is beyond the block)
        jae @@hard
        mov bIdx,ax                     ; inside: rewind bIdx, no DOS
        ret
        else
        GET32 curPos,ax,dx
        sub ax,word ptr bBase
        sbb dx,word ptr bBase+2
        jc @@hard                       ; curPos < bBase
        test dx,dx
        jnz @@hard                      ; farther than 64 KiB before it
        cmp ax,bLen
        je @@empty                      ; exactly the block end
        jae @@hard                      ; past the block
        mov bIdx,ax                     ; inside: rewind bIdx, no DOS
        ret
        endif
@@empty:
        mov ax,bLen                     ; 3.01: advance bBase by the OLD
        add word ptr bBase,ax           ; bLen BEFORE zeroing it, so the
        adc word ptr bBase+2,0          ; invariant file_ptr == bBase+bLen
                                        ; holds. Without this bBase stayed
                                        ; at the old value while the DOS
                                        ; file pointer was at bBase+oldBLen:
                                        ; the next refill read the right
                                        ; bytes but left bBase stale by
                                        ; 32 KiB, so curPos = bBase+bIdx
                                        ; drifted, @@empty fired again on
                                        ; the next DrwDn1, the second block
                                        ; was SKIPPED, the file pointer
                                        ; raced ahead of curLine and hit
                                        ; EOF prematurely (~line 677 on a
                                        ; big file), ScrDn @@seof set
                                        ; eofSeen=1 and the gate froze
                                        ; cursor/PgDn/End
        xor ax,ax
        mov bIdx,ax
        mov bLen,ax                     ; consumed: refill forward
        ret
@@hard:                                 ; the real seek (fix 48's fallback)
        push cx                         ; CX survives (fix 117: PgUp needs
                                        ; it across ScrUp)
        ; 3.51 FIX: load the FULL 32-bit curPos before the SEEKBACK
        ; subtract. The 3.48 path did "mov ax,word ptr curPos / sub ax,
        ; SEEKBACK / sbb dx,0" with DX still holding residual state from
        ; the in-block test above:
        ;   * 8086 jc path: DX = high(curPos-bBase) after the sbb (often
        ;     0FFFFh on a backward seek) - the seek base landed near 4 GB
        ;   * 8086 jnz path: DX = non-zero high of the difference
        ;   * 386 jc/jae: DX was stale or held bLen from movzx
        ; Deep files then desynced bBase/bIdx, ScrUp rescans sought to
        ; the wrong place and navigation at the end hung or jumped.
        GET32 curPos,ax,dx              ; AX:DX = curPos (both builds)
        sub ax,SEEKBACK                 ; base = curPos - SEEKBACK
        sbb dx,0                        ; (clamped at BOF below)
        jnc @@hb
        xor ax,ax
        xor dx,dx
@@hb:   push ax                         ; park the clamped base
        push dx
        mov bx,hFile
        mov cx,dx                       ; CX:DX = base for AH=42h
        mov dx,ax
        mov ax,4200h
        int 21h
        pop dx,ax                       ; base back
        mov word ptr bBase,ax           ; fix 42's invariant: DOS ptr == bBase
        mov word ptr bBase+2,dx
        mov bLen,0
        call FillBuf                    ; 3.48: MATERIALIZE NOW so the fast
                                        ; paths (ring fetch, HexRow copy)
                                        ; see a live block. Same total DOS
                                        ; work, one call earlier.
        ; bIdx = curPos - bBase. With SEEKBACK <= 4096 the difference
        ; always fits 16 bits; the low-word sub is exact even across a
        ; 64K boundary (two's complement). FillBuf left bIdx=0 - overwrite.
        mov ax,word ptr curPos
        sub ax,word ptr bBase
        mov bIdx,ax                     ; 0..SEEKBACK, and bIdx <= bLen
                                        ; whenever the read returned data
        pop cx
        ret
SeekSoft endp

;------------------------------------------------------------------------------
; LoadFirst (3.00) - capture view #1: parse lines 0..22 STRAIGHT into
; their vCache slots (fixes 55/85, the CountLines capture phase, now
; the WHOLE load pass) and record their starts in vPos plus entry 23
; (the line below the view: the first Down's hot read). The full-file
; pre-scan is GONE - totLines ends at the number of lines this capture
; proved (0..23) and grows on demand from here (ScrDn's frontier reads,
; DrwCnt's cold repaints, WalkMax); eofSeen is set when the capture hit
; EOF, which makes the count final for short files. The trailing line
; without EOL still counts exactly: store-mode RdLine returns AL=1 for
; it (bytes were stored), so it rides the same INC32. The reader ends
; on the start of line totLines (or at EOF) with the bIdx invariant
; exact, vcValid armed: Main's first Draw paints from the slots with
; zero I/O. No progress bar here - the capture is one buffered block.
; 3.59: the boot calls this for TEXT files only - a binary boot sets
; hexMode first and skips the capture (Init's call site tells why).
;------------------------------------------------------------------------------
LoadFirst proc
        CLR32 totLines
        CLR32 curPos
        call SeekSoft
        .while (word ptr totLines < linesVis)
                mov ax,word ptr totLines        ; 3.42: ONE load feeds the
                mov dx,word ptr totLines+2      ; tag pair, the vTag index
                mov si,ax                       ; and SLOTPTR's AL (the old
                shl si,2                        ; note loaded totLines 4x:
                mov word ptr vTag[si],ax        ; 3.20: the tag = the line
                mov word ptr vTag[si+2],dx      ; BX, SI, AX, DX)
                SLOTPTR di,offset vCache,al     ; slot*256 (AL = the slot;
                                                ; clobbers AX - the tag is
                                                ; already stored)
                mov wDest,di
                VPSTORE si
                call RdLine
                mov wDest,offset lBuf
                .break .if (!al)
                INC32 totLines
        .endw
        mov ax,linesVis
        .if (word ptr totLines == ax)
                mov si,ax
                shl si,2                ; linesVis*4
                mov word ptr vTag[si],ax        ; 3.20: tag = linesVis
                mov word ptr vTag[si+2],0       ; (the below-line entry)
                VPSTORE si
        .else
                mov eofSeen,1
        .endif
        mov vcValid,1
        CLR32 vcTop
        mov vSlot,0
        mov cCnt,0
        ret
LoadFirst endp

;------------------------------------------------------------------------------
; RingInit - 3.76: size the STDIN scrollback ring. 3.75's ring was the
; near vCache's RSLOTS (64) slots - ~3 pages of Up from the bottom at
; 80x25, the "can only scroll back 3 pages" report. The 64 KiB segment
; cannot grow it (3.17: 96 slots already collided with the 50-row
; buffers), but a COM owns EVERY paragraph DOS mapped it: the MCB chain
; runs from the PSP to the segment at PSP:[2], so the memory past the
; first 64 KiB is ours and nothing else can claim it (no TSR, no DOS
; allocation - it sits INSIDE our own block; the stack rides SS:SP at
; the top of the FIRST 64 KiB and never reaches past it). The ring
; grows there: ringSeg = DS+1000h, ringN = the largest power of two of
; 256-byte slots that fits (floor(PSP:[2]-DS-1000h paragraphs / 16),
; cap 2048 - the slot address is the 16-bit ADD ringSeg + slot*16, and
; an ADD WRAPS: the top slot must satisfy DS+1000h+(ringN-1)*16 <=
; 0FFFFh, which for 2048 slots means DS <= 700Fh - guarded below, the
; fix-245 lesson about lost carries (2048 slots = 512 KiB = 89 pages
; at 80x25, 42 at 50 rows). A block that ends inside
; the first 64 KiB (LOADFIX-style low memory) falls back to the NEAR
; ring addressed as its own paragraph: ringSeg = DS + ((vCache+15)/16)
; (runtime shifts - 3.76b: the assembly-time pad over these $-derived
; equates hit ASMC's A2026 "constant expected"), so slot s lives at
; DS:(ringSeg-DS)*16 + s*256 - the first paragraph AT or after vCache.
; If vCache is not 16-aligned the ring's head shifts up to 15 bytes
; past it and the 64-slot tail reaches up to 15 bytes into vPos -
; file-mode state a STDIN session never reads (and Init's vPos clear
; runs after RingInit anyway). NOTHING is cleared:
; DOS hands far memory over with whatever it held, so RingPaint
; blank-guards rows at/past totLines and FillStdin grows totLines per
; line read - a slot is only ever read after the line that owns it was
; parsed into it, which is exactly the guarantee the cleared near ring
; gave (fix 97). The near fallback rides the same guard, so its clear
; is gone too (16 KiB less startup work). Clobbers AX BX; DS must be
; the PSP segment (it always is: .model tiny never re-bases DS).
;------------------------------------------------------------------------------
RingInit proc
        mov ringN,RSLOTS                ; the near fallback's size
        mov ax,RSLOTS-1
        mov ringMsk,ax
        mov ax,ds
        cmp ax,7010h                    ; 3.76: the 16-bit slot add must
        jae @@near                      ; not fold: a 2048-slot ring tops
                                        ; at DS+1000h+7FF0h, so DS past
                                        ; 700Fh (448 KiB of DOS/TSRs below
                                        ; the image - exotic) takes the
                                        ; near ring; smaller rings would
                                        ; still fit there, but the honest
                                        ; 64-line fallback is simpler
        mov ax,ds:[2]                   ; PSP:[2]: first segment PAST the
                                        ; block DOS gave this COM
        mov bx,ds
        sub ax,bx                       ; AX = the paragraphs we own
        sub ax,1000h                    ; minus the first 64 KiB
        jbe @@near                      ; nothing past it: near fallback
        if USE386                       ; 3.78: smartpp's P4 merge - the
        shr ax,4                        ; imm form is 186+, so the 8086
        else                            ; build keeps the four-step /16
        shr ax,1                        ; paragraphs -> slots (/16: one slot
        shr ax,1                        ; is 256 bytes = 16 paragraphs)
        shr ax,1
        shr ax,1
        endif
        mov bx,2048                     ; largest power-of-two fit, cap
@@f:    cmp ax,bx                       ; 2048 (see the DS guard above)
        jae @@fgot
        shr bx,1
        cmp bx,RSLOTS                   ; under 2x the near ring: not
        ja @@f                          ; worth the far block
@@near: mov bx,offset vCache            ; 3.76b FIX (the build's A2026):
        add bx,15                       ; the near fallback's paragraph
        if USE386                       ; index is computed at RUNTIME -
        shr bx,4                        ; the assembly-time forms (`=` +
        else                            ; AND / division over the $-
        shr bx,1                        ; derived BSS equates) ask ASMC
        shr bx,1                        ; for an absolute constant, and
        shr bx,1                        ; BSS values are offset-typed
        shr bx,1                        ; (fix 272's "no $ in IF" rule;
        endif                           ; ZPN stays legal because its
        mov ax,ds                       ; two offsets cancel). Round UP
        add bx,ax                       ; to the paragraph: slot 0 is the
        mov ringSeg,bx                  ; first one at or after vCache -
        ret                             ; ringSeg:0 = DS:that paragraph
@@fgot: mov ringN,bx
        dec bx
        mov ringMsk,bx
        mov ax,ds
        add ax,1000h
        mov ringSeg,ax                  ; the ring starts at the first
        ret                             ; paragraph past the 64 KiB line
RingInit endp

;------------------------------------------------------------------------------
; RingRd - 3.76: copy ring slot AX into lBuf (256 bytes) so the painters
; keep their DS:SI contract (WrCntRow reads the length byte at slot+255
; and the chars at slot+hPos from DS; its stores go to ES=video, so the
; ring can NOT ride DS during a paint). One slot copy per painted row:
; 128 word moves, ~0.2 ms on an 8086 - nothing next to the row paint.
; The slot's far address is ringSeg + slot*16 with offset 0: slot*256
; bytes is always paragraph aligned, so the segment side is a plain
; 16-bit ADD (it wraps across 64 KiB boundaries by itself - slots
; 256..2047 live in the paragraphs above). DS/ES/BX/DX/SI/BP preserved;
; AX CX DI clobbered.
;------------------------------------------------------------------------------
RingRd  proc
        push ds
        push es
        push si
        mov si,ds                       ; SI = the data segment (dest side)
        if USE386
        shl ax,4                        ; AX = slot*16 (paragraph units)
        else
        shl ax,1
        shl ax,1
        shl ax,1
        shl ax,1
        endif
        add ax,ringSeg                  ; DS is still data: the var reads
        mov ds,ax                       ; DS = the slot's segment (source)
        mov es,si                       ; ES = data (dest lBuf)
        xor si,si                       ; offset 0 - paragraph aligned
        mov di,offset lBuf
        mov cx,128                      ; 256 bytes
        rep movsw
        pop si
        pop es
        pop ds
        ret
RingRd  endp

;------------------------------------------------------------------------------
; RingWr - 3.76: copy lBuf (256 bytes) into ring slot AX. RdLine's
; store target (wDest) is a DS offset - parsing "straight into the
; slot" (fixes 50/85) rode the near vCache and cannot follow the ring
; out of the segment - so the parse lands in lBuf and one REP MOVSW
; ships the finished slot image (chars, NUL and the length byte at
; +255) into the ring. Called once per line read (FillStdin boot,
; ScrDn's frontier read): the copy rides the parse, not the paint.
; Same addressing as RingRd. DS/ES/CX/SI/DI/BX/DX/BP preserved; AX
; clobbered (the slot number in, garbage out).
;------------------------------------------------------------------------------
RingWr  proc
        push ds
        push es
        push cx
        push si
        push di
        mov si,offset lBuf              ; DS:SI = the parsed line
        if USE386
        shl ax,4                        ; AX = slot*16 (paragraph units)
        else
        shl ax,1
        shl ax,1
        shl ax,1
        shl ax,1
        endif
        add ax,ringSeg
        mov es,ax                       ; ES = the slot's segment (dest)
        xor di,di                       ; offset 0 - paragraph aligned
        mov cx,128                      ; 256 bytes
        rep movsw
        pop di
        pop si
        pop cx
        pop es
        pop ds
        ret
RingWr  endp

;------------------------------------------------------------------------------
; FillStdin - prime the STDIN ring with the first view: read up to
; LINES_VIS lines from the pipe. 3.76: the parse lands in lBuf (RdLine's
; near store target - fixes 50/85's straight-into-slot parse rode the
; near vCache) and RingWr ships each finished line into slot rIdx; one
; 256-byte copy per line rides the parse. totLines grows per line read
; NOW (it used to stay 0 until the first ScrDn): ScrDn's @@have gate
; reads it, RingPaint's blank guard reads it, and the status bar shows
; the real count from the first paint instead of the curLine+linesVis
; estimate. The boot read proving EOF (a pipe shorter than the view -
; the (n+1)th RdLine hit EOF and broke the loop with AL=0) sets
; eofSeen: totLines is FINAL, so the status shows the honest
; "Line 1/N 100%" right away instead of the estimate until the first
; key (ScrDn only learns EOF on its own first read).
;------------------------------------------------------------------------------
FillStdin proc
        mov cx,linesVis
        .repeat
                mov wDest,offset lBuf   ; the store before the call holds
                call RdLine             ; for the whole proc (3.75's note)
                .break .if (!al)
                inc rIdx                ; 3.76c FIX (the blank-screen bug):
                mov ax,rIdx             ; the slot MUST equal the LINE
                call RingWr             ; number (RingPaint reads line j from
                                        ; slot j mod ringN) - the previous
                                        ; order wrote line 1 into slot 0 and
                                        ; every view shifted up one line,
                                        ; with the bottom row on an unwritten
                mov ax,ringMsk          ; slot; slot 0 now stays unused until
                and rIdx,ax             ; the ring wraps around (line 64)
                INC32 totLines          ; 3.76: line j read -> totLines = j+1
        .untilcxz
        SET32 curLine,1,0               ; 3.76c FIX (curLine=0): the boot clear
                                        ; left curLine 0, so the first paint
                                        ; read slots 0..N - and slot 0 is
                                        ; NEVER written now - the top row
                                        ; rendered blank and every row showed
                                        ; the line one above its number (the
                                        ; status printed "Line 1" from its own
                                        ; +1 while the paint started at slot 0).
                                        ; The view top is line 1 = slot 1.
        test al,al                      ; the break's AL rides here: 1 = the
        jz @@fse                        ; view filled, 0 = EOF proved short
                                        ; (3.78: smartpp's P8 - TEST answers
                                        ; the same ZF without the write-back)
        ret
@@fse:  mov eofSeen,1                   ; totLines is final (3.18's rule):
        ret                             ; the gauge/status go exact at once
FillStdin endp

;------------------------------------------------------------------------------
; RingPaint - paint the merged view buffer as the content window (fix
; 56, split out of DrwCnt; fix 85: ONE buffer now): row i shows line
; curLine+i, which lives in slot (curLine+i) mod ringN (line j is slot
; j mod ringN by construction); the walk starts at slot curLine mod
; ringN and wraps once. 3.76: TWO walkers behind one MOD32. The STDIN
; ring (ringSeg != 0, RingInit) stages every row through RingRd - its
; slots live at ringSeg + slot*16, out of DS's reach - and blank-guards
; rows at/past totLines: the far block arrives UNCLEARED, so "never
; parsed" must not paint junk (it paints the same A_CONT spaces the
; cleared near slot's zero length byte produced - fix 97's look). The
; near fallback rides the same guard, so its 16 KiB boot clear is gone.
; File mode (ringSeg = 0) keeps the 3.17 near walk byte-identical: the
; view-cache slots at vCache (ringN = LINES_VIS), the captured first
; view and Home included - the 3.17 FIX's constant. DrwCnt picks this
; painter for both.
;------------------------------------------------------------------------------
RingPaint proc uses ax bx cx dx si di bp
        mov es,vSeg
        mov bx,ringN
        MOD32 curLine                   ; 2.10 (245): DX = curLine mod ringN
                                        ; - the 32-bit two-DIV remainder,
                                        ; exact for any line number
        .if (ringSeg)
                ; 3.76: the STDIN ring. SI = the slot INDEX (RingRd takes
                ; it in AX); the wrap is a compare against ringN. DX:AX
                ; counts down the rows that hold data (totLines-curLine,
                ; clamped at 0 - the invariant curLine < totLines holds
                ; for every STDIN view: ScrDn grows totLines before it
                ; moves, FillStdin counts its boot reads, Home/ScrUp
                ; stop at the ring base).
                mov si,dx               ; SI = the slot cursor (index)
                GET32 totLines,ax,dx    ; DX:AX = totLines - curLine
                sub ax,word ptr curLine
                sbb dx,word ptr curLine+2
                jnc @F
                xor ax,ax               ; nothing proven: the whole view
                xor dx,dx               ; blanks (an empty pipe's first
        @@:                             ; paint lands here)
                mov di,rowLen           ; 3.23: row 1, column 1
                add di,2                ; WrCntRow never touches it
                mov cx,linesVis
                .repeat
                        mov bp,di
                        push cx,si
                        test dx,dx      ; the countdown pair hit zero:
                        jnz @@rgc       ; every row below totLines is
                        test ax,ax      ; unwritten ring - blank
                        jz @@rgb
        @@rgc:          sub ax,1
                        sbb dx,0
                        push ax         ; the countdown parks across the
                        mov ax,si       ; call (RingRd takes the slot in
                        call RingRd     ; AX, keeps SI/DX/ES)
                        pop ax
                        mov di,bp       ; 3.76c FIX (the empty-view bug):
                        mov si,offset lBuf ; RingRd CLOBBERS DI (its REP
                        call WrCntRow   ; MOVSW ends at lBuf+256), and this
                        jmp @@rga       ; loop called WrCntRow with that
                                        ; DI - every STDIN row painted at
                                        ; B800:48AC, far past the 4 KiB
                                        ; text page: the content window
                                        ; stayed as Init's chrome left it
                                        ; (blank) on BOTH builds while the
                                        ; title/status/bar showed. DrwUp1/
                                        ; DrwDn1 already reloaded DI after
                                        ; their RingRd; the loop does it
                                        ; here now (BP held the row).
        @@rgb:          mov ax,A_CONT or ' '
                        mov cx,visCols
                        rep stosw       ; fix 97's cleared-slot look
        @@rga:          mov di,bp
                        add di,rowLen
                        pop si
                        inc si          ; next slot (mod ringN)
                        cmp si,ringN
                        jb @F
                        xor si,si
                @@:
                        pop cx
                .untilcxz
                ret
        .endif
        SLOTPTR si,offset vCache,dl     ; SI = vCache + slot*256
        if USE386
        mov ax,ringN                    ; the wrap limit (ringN*SLOTSZ +
        shl ax,8                        ; vCache) is loop-invariant: hoisted
        else                            ; here once (fix 95 - the per-row
        mov ah,byte ptr ringN           ; version paid a shl ax,8 chain x 23
        xor al,al                       ; rows); fix 157: the AH trick does
        endif                           ; it in 2 instructions on an 8086
        add ax,offset vCache            ; (ringN < 256); -3 keeps the native
        mov dx,ax                       ; immediate shift. DX is free:
                                        ; 3.71 NOTE: smart.inc's movzx does
                                        ; NOT replace this pair - movzx
                                        ; loads but never SHIFTS, and a
                                        ; "movzx + shl ax,8" re-expands the
                                        ; shl ax,8 chain on the 8086 (fix
                                        ; 95's exact regression). The split
                                        ; is per-build-optimal, not an
                                        ; encapsulated pattern.
        mov di,rowLen                   ; 3.23: row 1, column 1
        add di,2                        ; WrCntRow never touches it
        mov cx,linesVis
        .repeat
                mov bp,di
                push cx,si
                call WrCntRow
                pop si
                add si,SLOTSZ
                cmp si,dx
                jb @@k
                mov si,offset vCache    ; wrap to the oldest slot
@@k:            mov di,bp
                add di,rowLen
                pop cx
        .untilcxz
        ret
RingPaint endp

;------------------------------------------------------------------------------
; Main - key dispatch. Left/Right/Ctrl+Left/Ctrl+Right scroll the
; horizontal window (fix 47); STDIN scrolls inside the ring window
; (fix 85 - 64 lines near since 3.17, up to 2048 far since 3.76).
;------------------------------------------------------------------------------
Main proc
        .if (!isFile)
                call FillStdin          ; prime the ring with view #1
        .endif
        call Draw
@@lp:   ; wait for a keystroke: the BIOS ring (0040h) is checked FIRST,
        ; so a key that arrived while the last key was being handled is
        ; taken with ZERO extra latency (fix 77) - INT 28h and the mouse
        ; poll run only while really idle (fixes 25/26), and 3.39 sleeps
        ; in HLT there: the key's own IRQ1 wake ends the halt, so it is
        ; dispatched the moment the BIOS handler finishes
@@poll: KeyAvail              ; ZF=1: ring empty
        jnz @F                  ; 2.14 (262): a key waits: serve it now.
                                ; The 2.12/2.13 ".break .ifnz" emitted the
                                ; INVERSE jump under SMART.INC v3.x (the
                                ; bare-flags break was built from the
                                ; renamed conditional jumps and took the
                                ; je of the je/jne macro pair), the poll
                                ; served a phantom key with the ring empty
                                ; and the next pass spun in INT 28h - the
                                ; 2.13 freeze. The raw jnz rides __Jcc,
                                ; whose polarity is always right.
        int 28h                 ; DOS idle: TSRs/multitaskers run
        .if (mPres)             ; 3.42: EVERY idle pass polls - the hlt
                call MousePoll  ; caps the pass rate at 18.2 Hz + events,
        .endif                  ; so the fix-81 mod-8 throttle is GONE:
                                ; under the halt it polled 2.27x/s and a
                                ; static click waited <= 7 ticks (385 ms)
                                ; for its poll window, while the click's
                                ; own IRQ12 wake now serves it in THIS
                                ; pass (<1 ms). INT 33h AX=3 at 18.2 Hz
                                ; costs ~0.2% of an 8088; idleCnt is
                                ; retired (the pad byte keeps the word
                                ; block below even-aligned).
        hlt                     ; 3.39: SLEEP until any unmasked IRQ -
                                ; a keypress wakes the CPU the instant
                                ; the BIOS INT 09h handler queues the
                                ; key (the handler's IRET returns to
                                ; the instruction AFTER this hlt), so
                                ; worst-case key latency is no longer
                                ; "finish the INT 28h chain + mouse
                                ; poll first" - it is the IRQ handler
                                ; time alone. Idle CPU drops from 100%
                                ; to just the wake passes (timer 18.2
                                ; Hz + real events). IF=1 invariant: we
                                ; never cli - with IF=0 a halt would
                                ; hang forever (no NMI source). The
                                ; timer tick wakes us too, keeping INT
                                ; 28h at 18.2 Hz: TSRs/print spoolers
                                ; still get their time slices. The drag
                                ; wait (@@wr) sleeps the same way since
                                ; 3.43 - the mouse packet's own IRQ12/4
                                ; and the timer tick keep it live.
mwke:   jmp @@poll              ; 3.45: labeled HLT wake path - the CPU
                                ; resumes HERE when the IRQ lands, and
                                ; SMARTPP's P13 flow model treats hlt as
                                ; a terminator: without the label it
                                ; DELETED this jump, and a timer-tick
                                ; wake fell straight into ReadKey on a
                                ; possibly-empty ring (the idle mouse
                                ; poll also stopped while a key was
                                ; waited for)
@@:
        call ReadKey            ; pop the keystroke from 0040h
        mov keyScan,ah                  ; handlers clobber AX
        mov byte ptr moved,0            ; flag: "something moved" - ONLY the
        jmp @@disp                      ; first key of a burst clears it
@@got:  mov keyScan,ah                  ; 3.43: the COALESCE drain re-enters
                                ; here with a popped repeat - same scan
                                ; code, repCnt counts it, no paint yet.
                                ; moved CARRIES OVER: a burst's drained
                                ; repeat can hit EOF (ScrDn answers AL=0)
                                ; and resetting the flag here would leave
                                ; or moved,al with 0 -> jz @@lp -> the
                                ; FIRST key's move never painted (the
                                ; stale-screen case the 3.43 simulation
                                ; caught: [Down moves, Down at EOF]).
@@disp: .switch pascal ah
        .case 01h                       ; ESC
                jmp @@quitmain
        .case 48h                       ; Up
                call ScrUp              ; AL=1 only if it really moved
        .case 50h                       ; Down
                call ScrDn
        .case 49h                       ; PgUp
                mov cx,linesVis
                .for (: cx: cx--)
                        call ScrUp      ; CX survives ScrUp too (fix 117:
                        or moved,al     ; Seek preserves it)
                        ; 3.27 FIX (the "PgUp se cuelga al final" report):
                        ; this loop has NO DrwUp1 between the ScrUps, so
                        ; nothing refreshed the moved-to top's vPos note.
                        ; From iteration 2 the top's slot was stale and
                        ; ScrUp fell to @@upgo -> GoLine - which (the ring
                        ; still anchored near EOF after End) re-walked
                        ; from BOF: 22 whole-file walks per PgUp, minutes
                        ; of disk I/O on the 9845-line source (the
                        ; "hang"). Note the new top's start here: every
                        ; following iteration takes the cheap fetch +
                        ; local-rescan path. AX/DX/BX are free (CX is
                        ; the loop counter, fix 117).
                        test al,al
                        jz @@punos      ; didn't move: nothing to note
                        ; 3.46: !hexMode - ScrUp's hex branch is pure
                        ; arithmetic and never reads the ring; noting
                        ; row numbers as text tags was pointless work
                        ; x23 per hex PgUp (harmless - the hex toggle
                        ; clears cCnt/vcValid on both sides - but the
                        ; ring belongs to the text layer only).
                        .if (isFile && !hexMode)
                                mov bx,word ptr curLine
                                mov ax,bx
                                mov dx,word ptr curLine+2
                                and bx,VPOSN-1
                                shl bx,2        ; BX = (curLine mod 64)*4
                                mov word ptr vTag[bx],ax
                                mov word ptr vTag[bx+2],dx
                                VPSTORE bx
                        .endif
@@punos:
                .endf
        .case 51h                       ; PgDn
                mov cx,linesVis
                .for (: cx: cx--)
                        call ScrDn      ; CX survives (RdLine's uses list,
                        or moved,al     ; SeekSoft 117; fix 101)
                .endf
                ; 3.19 FIX: DrwCnt's cold fill parses from curPos - after
                ; the loop the reader sits on the FRONTIER (the line below
                ; the new bottom), so the view showed a page BELOW the
                ; status line and the misplaced fill poisoned vPos/slots
                ; for later Downs. Re-anchor on the new top: the slot is
                ; the pre-PgDn paint's below-line note (or ScrDn's own),
                ; exact for any file position. File mode only: STDIN's
                ; RingPaint never touches vPos.
                ; 3.46 FIX (the "PgDn se arrastraba en Hex" report): HEX
                ; never runs this. curLine is a HEX ROW there, the vTag
                ; ring holds TEXT line tags, so the validate could only
                ; mismatch (-> GoLine, which walks FROM BOF parsing text
                ; lines 0..curLine: O(N) PER PgDn - the drag grew with
                ; depth, ~seconds by row 3312) or match a hex-note row
                ; tag whose vPos is garbage. And the paint needs none of
                ; it: Draw's hex branch is HexDraw, whose rows derive
                ; their own (curLine+bp)*16 offsets, SeekSoft themselves
                ; and OVERWRITE curPos per row.
                .if (isFile && moved && !hexMode)
                        mov bx,word ptr curLine
                        mov ax,bx
                        mov dx,word ptr curLine+2
                        and bx,VPOSN-1
                        shl bx,2        ; BX = (curLine mod 64)*4
                        cmp word ptr vTag[bx],ax        ; 3.20: VALIDATE -
                        jne @@pdwlk     ; a walk-aliased slot would make
                        cmp word ptr vTag[bx+2],dx      ; the cold fill
                        jne @@pdwlk     ; parse a FOREIGN top line
                        POS2CUR vPos,bx,dx      ; 3.64: the fold (3.54's
                                                ; dword top fetch, both
                                                ; builds' expansions kept)
                        jmp @@pdrd
@@pdwlk:                ; 3.20: stale: GoLine re-derives the top exactly
                        ; (CX is free: the PgDn loop ended)
                        GET32 curLine,cx,si
                        call GoLine
@@pdrd:         .endif
        .case 47h                       ; Home
                xor al,al
                .if (isFile)
                        CLR32 curLine
                        mov hPos,0
                        CLR32 curPos
                        mov cCnt,0
                        mov cHead,0
                        mov vcValid,0
                        mov hFull,0
                        mov cntMode,0
                        mov wDest,offset lBuf
                        ; SeekSoft: after End, bBase is near EOF so
                        ; curPos=0 < bBase takes @@hard (DOS to BOF).
                        call SeekSoft
                        mov al,1
                .else
                        GET32 totLines,ax,dx
                        CLAMP32 @@hc, ringN     ; 3.76: ringN is RingInit's
@@hc:                   CMP32J dx,ax,curLine,@@hm,@@hd  ; runtime size (64
                                                        ; near, up to 2048
                                                        ; far - the 3.10
                                                        ; audit's sub/k form
                                                        ; takes the memory
                                                        ; operand as-is)
@@hm:                   SET32 curLine,ax,dx
                        mov hPos,0
                        mov al,1
@@hd:
                .endif
        .case 4Fh                       ; End
                xor al,al               ; 2.13 (260): the no-move paths
                                        ; (@@hno/@@endn) return with the
                                        ; ENTRY AL live - E0h on an
                                        ; extended End - and or moved,E0h
                                        ; repainted the unchanged view
                .if (hexMode)           ; fix 177: the last hex ROW, not the
                        HEXROWS          ; DX:AX = hex rows (2.10/246)
                        mov bx,linesVis         ; 3.17 runtime
                        sub ax,bx
                        sbb dx,0
                        jnc @@hset
                        xor ax,ax
                        xor dx,dx
@@hset:                 CMP32J dx,ax,curLine,@@hmo,@@hno
@@hmo:                  SET32 curLine,ax,dx
                        mov al,1
@@hno:
                .elseif (isFile)
                        ; 3.04: End pays ONE full pass per file, once.
                        ; KNOWN (eofSeen): the 3.02c near-end seek + tail
                        ; WalkMax (it already walks <= 32 KiB - nothing
                        ; to gain) keeps the exact totLines/curLine.
                        ; UNKNOWN: CountFull - a flat block scan from BOF
                        ; that counts the line ends straight out of the
                        ; buffer (SWAR dwords on the 386, pairs on the
                        ; 8086) and keeps the ring exact, so the last
                        ; view positions with no second pass. A real EOF
                        ; finalizes the total; an ESC abort (per 32 KiB
                        ; block, ESC consumed) leaves the frontier
                        ; contract: totLines grows to the count, eofSeen
                        ; stays 0, the view shows the last lines PROVEN,
                        ; Up works inside the ring, Home always rewinds
                        ; to real BOF. No more 677 trap, no slow first
                        ; End, and the total is exact after the pass.
                        mov bl,eofSeen
                        push bx                         ; save known-flag
                        CPY32 tmpPos,totLines           ; save total
                        .if (bl)                        ; KNOWN (3.02c):
                                GET32 totLines,ax,dx
                                mov bx,linesVis         ; 3.17 runtime
                                sub ax,bx
                                sbb dx,0
                                jnc @@ef
                                xor ax,ax
                                xor dx,dx
@@ef:                           cmp dx,word ptr curLine+2
                                jne @@doend
                                cmp ax,word ptr curLine
                                je @@endpop             ; already at end
@@doend:                        SET32 curLine,ax,dx
                                ; near-end seek + the tail walk
                                GET32 fileSize,ax,dx
                                CLAMP32 @@se2, BACKSCAN 
@@se2:                          SET32 curPos,ax,dx
                                mov cCnt,0
                                call SeekSoft
                                .if (word ptr curPos || word ptr curPos+2)
                                        mov cntMode,1
                                        call RdLine
                                        mov cntMode,0
                                        .if (!al)
                                                CLR32 curPos
                                                mov cCnt,0
                                                call SeekSoft
                                        .endif
                                .endif
                                mov cx,0FFFFh
                                mov si,cx
                                mov vcValid,0
                                call WalkMax
                        .else                           ; UNKNOWN (3.04):
                                ; 3.07: if a saved count frontier exists
                                ; (a prior End was aborted mid-file), RESUME
                                ; from cfPos with DI:BP = cfLines so the
                                ; running total is absolute. The frontier is
                                ; the start of the next uncounted line (a
                                ; clean line boundary @@cabort materialized),
                                ; so the scan resumes on a line edge with no
                                ; pending CR. curPos = cfPos, then CountFull
                                ; hard-seeks to it. cfValid is cleared at EOF
                                ; and on file open, so the first End on a fresh
                                ; file (cfValid=0) scans from BOF as before.
                                .if (wrapOn)
                                        ; 3.09: in wrap mode a "line" is a
                                        ; visual ROW, which only RdLine can
                                        ; count - CountFull counts raw CR/LF
                                        ; lines (wrong total, wrong last view).
                                        ; Walk from BOF with WalkMax instead.
                                        CLR32 curPos
                                        mov cx,0FFFFh
                                        mov si,cx
                                        mov vcValid,0
                                        call WalkMax
                                .elseif (cfValid)
                                        GET32 cfPos,ax,dx
                                        ; 3.07 guard 1: a frontier past
                                        ; fileSize is stale (the file shrank or
                                        ; cfPos was the EOF mark) - fall to BOF.
                                        cmp dx,word ptr fileSize+2
                                        jb @@cfchk
                                        ja @@cfbof
                                        cmp ax,word ptr fileSize
                                        jb @@cfchk
@@cfbof:                                CLR32 curPos
                                        jmp @@cfgo
                                        ; 3.07 guard 2: only RESUME when the
                                        ; frontier is past BACKSCAN (>= 32 KiB
                                        ; in). Below that the file is small or
                                        ; the abort was near BOF - a full BOF
                                        ; scan is cheap AND keeps the ring
                                        ; correct (the ring would only hold
                                        ; [cfLines..T], missing [0..cfLines-1],
                                        ; so GoLine's last-view read of
                                        ; cache[cHead-LINES_VIS] or
                                        ; cache[cHead-cCnt] could land on a line
                                        ; before the frontier the ring does not
                                        ; have). Resuming past BACKSCAN means
                                        ; totLines >> cfLines+LINES_VIS, so the
                                        ; last view's top (T-LINES_VIS) is well
                                        ; past cfLines and inside the ring.
@@cfchk:                                sub ax,BACKSCAN
                                        sbb dx,0
                                        jc @@cfbof        ; cfPos < BACKSCAN: BOF
                                        add ax,BACKSCAN   ; restore cfPos (the sub
                                        adc dx,0          ; was just a threshold test)
                                        SET32 curPos,ax,dx
@@cfgo:                                 mov vcValid,0           ; one pass,
                                        call CountFull          ; from curPos
                                .else
                                        CLR32 curPos            ; CountFull: the
                                        mov vcValid,0           ; one full pass,
                                        call CountFull          ; from BOF
                                .endif
                        .endif
                        ; place reader on last-view top from cache.
                        ; 3.30 FIX: the known flag is popped at @@ecl,
                        ; AFTER the linesVis math below (which needs BX
                        ; and would destroy BL) but BEFORE the first
                        ; branch that reads it - the KNOWN branch must
                        ; pick its own landing math (BX is re-pushed
                        ; around the notes, which clobber it).
                        mov ax,di
                        mov dx,bp
                        mov bx,linesVis         ; 3.17 runtime
                        sub ax,bx
                        sbb dx,0                ; AX:DX = DI:BP - linesVis:
                        jnc @@ecl               ; > 0 = the walk proved more
                        xor ax,ax               ; than a full view, so the
                        xor dx,dx               ; ring holds the whole window
@@ecl:                  pop bx                          ; BL = was known
                        ; and the cache read below is safe; 0 = too shallow
                        .if (bl)
                                ; 3.30 FIX (KNOWN, "End y despues el visor
                                ; salta a lineas del final" class): the
                                ; tail walk numbers lines from the SEEK
                                ; POINT, so DI:BP-linesVis is NOT a line
                                ; number. The landing top's ABSOLUTE
                                ; number is curLine (set at @@doend to
                                ; totLines-linesVis). The old code tagged
                                ; vPos/vTag with DI:BP-linesVis in this
                                ; branch too: a small FALSE line number
                                ; whose ring slot held an EOF-region byte
                                ; offset - visiting that line later
                                ; validated the false tag and SeekSoft'd
                                ; the reader to the end of the file. An
                                ; ESC-aborted tail walk ALSO poisoned the
                                ; cache read below (its ring stops at the
                                ; abort frontier, not at the landing):
                                ; the landing pair is forced to 0 there,
                                ; which routes to GoLine. 3.57 FIX: the
                                ; forced pair is CX:DX - the 3.48 gate
                                ; below reads CX:DX (curLine for KNOWN),
                                ; and the 3.30 zeroing of AX:DX was left
                                ; dead by that round: an ESC-aborted
                                ; KNOWN walk with cCnt > linesVis took
                                ; the deep branch again and read
                                ; cache[cHead-linesVis] = start(frontier-
                                ; linesVis) under the VALID tag curLine
                                ; (the 3.30 poison class: the view landed
                                ; ~23 lines above the abort frontier while
                                ; the status named the last page). AX:DX
                                ; is dead after the gate. The UNKNOWN walk
                                ; (BOF / cfPos resume) IS absolute:
                                ; CX:DX = AX:DX as before.
                                GET32 curLine,cx,dx
                                test escHit,1
                                jz @@knok
                                xor cx,cx
                                xor dx,dx
@@knok:
                        .else
                                mov cx,ax               ; 3.19: low16(curLine)
                        .endif                          ; DX = its high word
                        push bx                         ; BL across the notes
                        .if (cx || dx)                  ; landing past row 0
                                ; 3.48 GATE: the ring DEPTH decides. The
                                ; old .if (ax || dx) tested the
                                ; proven-minus-linesVis pair, but KNOWN's
                                ; GET32 curLine,cx,dx above had already
                                ; overwritten DX with high(curLine): a
                                ; >=64K-line file whose tail walk proved
                                ; < linesVis+1 lines (a huge-line file)
                                ; passed the gate on DX alone and the notes
                                ; read OUTSIDE the valid ring window -
                                ; stale starts under VALID absolute tags
                                ; (the 3.30 poison class: the first Up
                                ; fetched one and SeekSoft'd mid-file).
                                ; cCnt IS the depth: the walk pushed every
                                ; proven line since the mov cCnt,0 above,
                                ; and the PgUp window T-N..T-1 (plus the
                                ; landing top's note) needs the ring to
                                ; reach linesVis+N entries back.
                                .if (cCnt > linesVis)
                                mov si,cHead
                                sub si,linesVis
                                and si,CACHE_MSK
                                shl si,2
                                POS2CUR cache,si,ax     ; 3.64: the fold
                                                        ; (3.53's dword
                                                        ; load; AX was the
                                                        ; 8086 high scratch)
                                mov bx,cx               ; 3.48: note the landing
                                and bx,VPOSN-1          ; top too: the next PgDn's
                                shl bx,2                ; re-anchor validates it
                                ; 3.52 FIX: store LOW then HIGH of curPos into
                                ; vPos (the cache load above left AX=HIGH on
                                ; the 8086 path; writing AX into vPos[bx] put
                                ; hi in the low half and the paint after End
                                ; snapped to BOF). 3.53: 386 uses one dword.
                                VPSTORE bx              ; 3.64: the fold - this
                                                        ; was the one hand-
                                                        ; written VPSTORE copy
                                mov word ptr vTag[bx],cx
                                mov word ptr vTag[bx+2],dx
                                ; 3.48 (the "PgUp hace parones en modo
                                ; texto" round): the PGUIP WINDOW [T-N..T-1].
                                ; The first PgUp after End validates slot(T-1)
                                ; row by row going UP; End noted only T and
                                ; T-1, so rows 2..23 each found a stale slot
                                ; and fell to ScrUp's 512-back exact rescan
                                ; (~300 extra parses + up to 23 out-of-block
                                ; seeks for ONE page, after EVERY End). The
                                ; tail walk pushed the lines ABOVE the landing
                                ; too (cache[cHead-linesVis-i] = start(T-i)),
                                ; so note N of them: N = min(linesVis,
                                ; CACHE_SZ-linesVis, cCnt-linesVis) - every
                                ; ring distance k = linesVis+1..linesVis+N
                                ; stays <= CACHE_SZ (no ring alias) and
                                ; <= cCnt (no stale read). The tags MUST be
                                ; CX:DX (absolute): the tail walk numbered
                                ; lines from the SEEK POINT, so DI:BP is not
                                ; a line number here. The walk index wraps by
                                ; AND - the old cache[si-4] T-1 note at ring
                                ; index 0 addressed cache-4 = bBuf's tail
                                ; (~1/64 of End presses noted bBuf garbage as
                                ; T-1's start under a VALID tag; the first Up
                                ; fetched it, SeekSoft'd mid-file and the next
                                ; rescan anchored on the junk).
                                mov ax,cCnt
                                sub ax,linesVis         ; cCnt - linesVis
                                mov bx,CACHE_SZ
                                sub bx,linesVis         ; the no-alias bound
                                cmp ax,bx
                                jbe @@en1
                                mov ax,bx
@@en1:                          cmp ax,linesVis         ; the no-overkill bound
                                jbe @@en2
                                mov ax,linesVis
@@en2:                          mov bx,ax               ; BX = N
                                sub cx,ax               ; the tag pair: T-N..T-1
                                sbb dx,0
                                mov si,cHead
                                sub si,linesVis
                                sub si,bx               ; entry(T-N): sub before
                                and si,CACHE_MSK        ; AND wraps exactly (the
                                shl si,2                ; cache[si-4] fix)
                                mov bx,cx
                                and bx,VPOSN-1          ; BX = slot(T-N)*4
                                shl bx,2
                                ; 3.67 PERF: the stop IS loop-invariant.
                                ; 3.64 parked it in AX and the body ate it
                                ; (End hang). 3.65 recomputed every pass
                                ; because the register budget looked full
                                ; (AX/BX/CX:DX/SI walk the loop, DI:BP hold
                                ; the absolute count for the UNKNOWN
                                ; finalize below, BL on the stack). DI is
                                ; NOT used *inside* the loop - only its
                                ; value must survive it. Push DI, park the
                                ; stop there, restore after: the hoist is
                                ; safe and the recompute cost is gone.
                                push di
                                mov di,cHead            ; stop = landing top
                                sub di,linesVis         ; entry (exactly N
                                and di,CACHE_MSK        ; steps, no pre-walk
                                shl di,2                ; entry past window)
@@epg:                          cmp si,di
                                je @@epd
                                mov ax,word ptr cache[si]
                                mov word ptr vPos[bx],ax
                                mov ax,word ptr cache[si+2]
                                mov word ptr vPos[bx+2],ax
                                mov word ptr vTag[bx],cx
                                mov word ptr vTag[bx+2],dx
                                add cx,1                ; the tag climbs to T-1
                                adc dx,0
                                add si,4
                                cmp si,CACHE_SZ*4
                                jb @@ep2
                                xor si,si
@@ep2:                          add bx,4                ; the slot walk CAN wrap:
                                cmp bx,VPOSN*4          ; <= N <= linesVis slots
                                jb @@epg                ; over a 64-entry ring
                                xor bx,bx
                                jmp @@epg
@@epd:                          pop di                  ; restore count low
                                .else
                                ; 3.30 FIX: the ring is SHALLOW (a huge-line
                                ; file where BACKSCAN covers < linesVis+1
                                ; lines). The old fallback read the walk's
                                ; FIRST entry (line totLines-DI:BP) - a page
                                ; BELOW the true landing while curLine said
                                ; totLines-linesVis: the status and the view
                                ; lied to each other and the fill re-noted
                                ; the wrong starts. KNOWN: GoLine walks
                                ; exactly to curLine (row 0 included) and
                                ; heals the tags. 3.48: UNKNOWN lands here
                                ; TOO now - a cfPos resume whose tail pass
                                ; proved <= linesVis lines lands past the
                                ; ring window (T-1 < cfLines), and the old
                                ; skip left curPos on the walk's frontier:
                                ; the fill then parsed a page BELOW the
                                ; status line (the 3.19 class). curLine is
                                ; still the PRE-END view there, so GoLine
                                ; gets the landing pair CX:DX directly; the
                                ; DI:BP-based re-set below recomputes the
                                ; same number.
                                .if (bl)
                                        GET32 curLine,cx,si     ; 3.31: the
                                        call GoLine             ; count pair
                                .else                           ; is explicit
                                        mov si,dx               ; 3.48: CX:DX = the
                                        call GoLine             ; landing; GoLine's
                                .endif                          ; pair is CX:SI
                                .endif
                        .else
                                .if (bl)
                                        GET32 curLine,cx,si     ; 3.31: the
                                        call GoLine     ; count pair; KNOWN
                                .else                           ; landing 0: BOF
                                mov si,cHead            ; UNKNOWN landing 0:
                                sub si,cCnt             ; the walk's first entry
                                and si,CACHE_MSK        ; (line 0: CountFull and
                                shl si,2                ; WalkMax start at BOF)
                                POS2CUR cache,si,ax     ; 3.64: the fold (the
                                                        ; pair fetch; AX was
                                                        ; the high scratch)
                                .endif
                        .endif
                        pop bx                          ; BL = was known
                        .if (bl)
                                CPY32 totLines,tmpPos   ; exact total back
                                mov eofSeen,1
                                ; curLine already set to tot-VIS above
                        .else
                                ; 3.04: CountFull grew totLines itself -
                                ; a real EOF finalized it (eofSeen=1), an
                                ; ESC abort left the frontier contract
                                ; (eofSeen=0). curLine = the count less
                                ; one view, so the ring (the last ~64
                                ; lines) can be popped with Up; Home
                                ; rewinds to real BOF; tailEnd stays
                                ; clear - Down's @@seof may finalize:
                                ; from the frontier an EOF read is the
                                ; honest end of the discovery.
                                mov ax,di
                                mov dx,bp
                                mov bx,linesVis         ; 3.17 runtime
                                sub ax,bx
                                sbb dx,0
                                jnc @@ucl
                                xor ax,ax
                                xor dx,dx
@@ucl:                          SET32 curLine,ax,dx
                        .endif
                        call SeekSoft
                        ; Flush BIOS keyboard ring so typematic End
                        ; does not re-enter CountFull after return.
                        push ds
                        mov ax,40h
                        mov ds,ax
                        mov ax,ds:[1Ah]
                        mov ds:[1Ch],ax
                        pop ds
                        mov al,1
                        jmp @@endn
@@endpop:               pop bx
@@endn:
                .else
                        ; STDIN: stream forward to the end of the pipe;
                        ; any queued key aborts the stream (fix 50) and
                        ; INT 28h keeps TSRs running while it drains (57)
                        xor bx,bx
                        .repeat
                                call ScrDn
                                .break .if (!al)
                                inc bx
                                int 28h
                                push bx                 ; 3.04: KeyAvail
                                KeyAvail                ; returns BX = the
                                pop bx                  ; ring head - the
                                                        ; counter rides the
                                                        ; stack across it
                        .untilnz
                        xor al,al                                ; 276: hoisted out of the .else
                        .if (bx)
                        mov al,1
                        .endif
                .endif
        .case 3Bh                       ; F1
                mov bx,offset helpTab
                mov cx,HLP_N
                mov dx,HLP_W
                call PopUp
        .case 44h                       ; F10
                mov bx,offset aboutTab
                mov cx,ABT_N
                mov dx,ABT_W
                call PopUp
        .case 4Bh                       ; Left: one column left (fix 47)
                xor al,al
                .if (hPos && !wrapOn && !hexMode) ; 2.02: no h-scroll in
                        dec hPos                ; wrap mode; 3.42: none in
                        mov al,1                ; hex either (HexDraw
                .endif                          ; ignores hPos - the old
                                                ; path repainted for
                                                ; nothing and the status
                                                ; showed a bogus "C n")
        .case 4Dh                       ; Right: one column right (47)
                xor al,al
                .if (!wrapOn && !hexMode) ; 2.02 wrap / 3.42 hex: no h-
                        mov dx,hWinMax ; scroll (the repaint was a no-op
                        .if (hPos < dx) ; and the status a bogus "C n").
                                inc hPos        ; 3.14: compare the memory
                                mov al,1        ; word - "mov ax,hPos" left
                        .endif                  ; AL=low(hPos) = a phantom
                .endif                          ; "moved" at the right edge
        .case 73h                       ; Ctrl+Left: ten columns (47)
                xor al,al
                .if (!wrapOn && !hexMode) ; 3.42: no h-scroll in hex
                        .if (hPos > 10)
                                sub hPos,10
                                mov al,1
                        .elseif (hPos)
                                mov hPos,0
                                mov al,1
                        .endif
                .endif
        .case 74h                       ; Ctrl+Right: ten columns (47)
                xor al,al
                .if (!wrapOn && !hexMode) ; 3.42: no h-scroll in hex
                        mov bx,hWinMax  ; 3.58: BX = hWinMax, one LEA parks
                        lea dx,[bx-10]  ; DX = hWinMax-10 - 3 bytes less
                                        ; than the 3.23 mov/sub/mov, flags
                                        ; dead (the .if re-compares); the
                        .if (hPos < dx) ; 3.14 AL-flag contract rides
                                add hPos,10     ; (loading hWinMax into AX
                                                ; re-ran 3.14's phantom-"moved"
                                                ; bug - AL keeps the flag)
                                mov al,1
                        .elseif (hPos < bx)
                                mov hPos,bx
                                mov al,1
                        .endif
                .endif
        .case 19h
                .if (al==10h)
                        call PrintFile
                        .endif
                        xor al,al                                ; 2.02g (fix 232): plain P/Alt+P must not repaint
        .case 1Eh
                .if (al==41h || al==61h)
                        xor al,al                                ; 276: hoisted - the no-pattern path sets AL=0
                        .if (srValid)
                        mov srBack,0
                        call DoSearch
                        .endif
                .else
                        xor al,al       ; 2.02g (fix 232): Ctrl+A/Alt+A
                .endif
        .case 21h
                .if (al==46h || al==66h)
                        ASKSEARCH sAskFind,0,0
                .else
                        xor al,al       ; 2.02g (fix 232): Ctrl+F/Alt+F
                .endif
        .case 1Fh
                .if (al==53h || al==73h)
                        ASKSEARCH sAskScan,0,1
                .else
                        xor al,al       ; 2.02g (fix 232): Ctrl+S/Alt+S
                .endif
        .case 2Bh
                ASKSEARCH sAskFind,0,0
        .case 35h
                ASKSEARCH sAskScan,0,1
        .case 29h
                ASKSEARCH sAskFindB,1,0
        .case 28h
                ASKSEARCH sAskScanB,1,1
        .case 07h
                .if (al==5Eh)
                        ASKSEARCH sAskFindB,1,0
                .else
                        xor al,al       ; 2.02g (fix 232): Ctrl+^
                .endif
        .case 2Fh                       ; V/v: back-scan (was V=stats, removed)
                .if (al==56h || al==76h)
                        ASKSEARCH sAskScanB,1,1
                .else
                        xor al,al       ; 2.02g (fix 232): Ctrl+V/Alt+V
                .endif
        .case 17h
                .if (al==49h || al==69h)
                        call ShowInfo
                        .endif
                        xor al,al                                ; 2.02g (fix 232): Ctrl+I/Alt+I must not repaint
        .case 22h                       ; fix 181: G goes to a line - 2.00's
                .if ((al==47h || al==67h) && isFile)
                                        ; 3.76 FIX (fix 231's class): the
                                        ; text path below walks WalkMax from
                                        ; BOF, and WalkMax reads through
                                        ; RdLine - on a pipe that CONSUMES
                                        ; the stream (curPos=0 does not
                                        ; rewind it), so G desynced the ring
                                        ; from the frontier and every later
                                        ; Down showed the wrong text - the
                                        ; exact corruption 231 fixed for the
                                        ; bookmarks. STDIN answers AL=0 (no
                                        ; prompt, no repaint); the oldest
                                        ; kept line is Home's to reach
                                        ; help promised "Ctrl+Home goto
                        mov si,offset sAskGoto ; line N" with no handler
                        mov di,offset gtBuf ; behind it; the parser and the
                        mov cx,10             ; prompt existed unused
                        call PopAsk
                        xor al,al        ; 276: the false path's AL=0, hoisted out of the .else
                        .if (cx)
                                mov si,offset gtBuf
                                call AtoU32           ; 2.10 (250): DX:AX = the
                                                      ; parsed 32-bit value (the
                                                      ; 16-bit AtoU wrapped a
                                                      ; typed 100000 into 34464)
                                .if (!carry?)
                                .if (hexMode)
                                        ; 3.42 FIX (G in hex view): case 22h
                                        ; had NO hexMode guard - the walk
                                        ; counted the BINARY's CR/LF lines and
                                        ; landed curLine wherever that walk
                                        ; broke off (a typed row past the
                                        ; text-line count: a wrong row or a
                                        ; blank dump); HexDraw then painted a
                                        ; hex row nobody asked for. Hex rows
                                        ; need NO walk - HexDraw seeks per row
                                        ; (the scrollbar's 3.41 MAPROW note) -
                                        ; so the jump is DIRECT: 1-based N ->
                                        ; 0-based row, clamped to the dump's
                                        ; last row; the typed-0 rule and
                                        ; CMP32J's no-repaint "already there"
                                        ; are the text path's.
                                        mov cx,ax               ; typed 0 -> row 0
                                        or cx,dx                ; (BOTH words zero - the
                                        jnz @@gdh0              ; AX-only test is the
                                        jmp @@gdhz              ; bug the text path fixes
@@gdh0:                                 sub ax,1                ; below)
                                        sbb dx,0
@@gdhz:                                 push dx,ax              ; the target parks on the
                                        HEXROWS                 ; stack; DX:AX = hex rows
                                        sub ax,1
                                        sbb dx,0                ; DX:AX = the LAST row
                                        pop cx,si               ; SI:CX = the target
                                        cmp si,dx               ; clamp: target = min(
                                        jb @@gdh                ; target, last row), the
                                        ja @@gdhx               ; unsigned pair compare
                                        cmp cx,ax
                                        jbe @@gdh
@@gdhx:                                 mov cx,ax
                                        mov si,dx
@@gdh:                                  CMP32J si,cx,curLine,@@gdhs,@@gn
@@gdhs:                                 SET32 curLine,cx,si
                                        mov al,1
                                        jmp @@gn
                                .endif
                                        mov cx,ax             ; typed 0 -> line 1:
                                        or cx,dx              ; BOTH words zero (the
                                        jnz @@gd0             ; hex path's idiom) -
                                        jmp @@gz              ; no decrement then, the
                                                              ; 3.42 FIX: the check
                                                              ; was AX-only - typed
                                                              ; 65536 (AX=0, DX=1)
                                                            ; read as "typed 0",
                                                            ; skipped the 1-based
                                                            ; decrement and landed
                                                            ; ONE line below the
                                                            ; request (the walk
                                                            ; limit AND SET32 used
                                                            ; the raw N). It stays
                                                            ; 0 only when BOTH
                                                            ; words are zero
@@gd0:                                  sub ax,1            ; 1-based -> 0-based
                                        sbb dx,0            ; (the pair decrement)
@@gz:                                   cmp dx,word ptr curLine+2   ; already there?
                                        jne @@gw            ; (the fix-39 note:
                                        cmp ax,word ptr curLine     ; extended keys arrive
                                        jne @@gw            ; with AL=E0h)
                                        xor al,al           ; 2.13 (259): the no-repaint
                                        jmp @@gn            ; default is set AFTER the
                                                            ; compares - AL is the low
                                                            ; byte of the target line
                                                            ; riding AX (fix 250): the
                                                            ; 2.12 order zeroed it first
                                                            ; and a typed "300" jumped
                                                            ; to 256 (2.11a measured)
@@gw:                                   mov cx,dx           ; CX:SI = the walk limit
                                        mov si,ax           ; (CX high, SI low)
                                        CLR32 curPos        ; 3.01: WalkMax no
                                        mov vcValid,0       ; longer resets curPos
                                        call WalkMax        ; walk to the target
                                                            ; (an ESC lands the
                                                            ; view on the frontier
                                                            ; the walk reached)
                                        jnc @@gcf                  ; 3.09: limit reached, but line T exists only if
                                        GET32 curPos,ax,dx ; the reader is still BEFORE the end of the file
                                                           ; (a Goto to lines+1 left a blank view): CF =
                                        sub ax,word ptr fileSize   ; curPos < fileSize; otherwise the last-view
                                        sbb dx,word ptr fileSize+2 ; branch below runs
@@gcf:
                                        .if (carry?)        ; limit reached: the
                                                SET32 curLine,si,cx ; reader is already
                                                                    ; on the target
                                        .else
                                                mov ax,di           ; DI:BP = lines proven
                                                mov dx,bp           ; (DI low, BP high)
                                                mov bx,linesVis         ; 3.17 runtime
                                                sub ax,bx
                                                sbb dx,0
                                                jnc @@gcl
                                                xor ax,ax
                                                xor dx,dx
@@gcl:                                   SET32 curLine,ax,dx
                                         .if (ax || dx)
                                                ; the same cache read as
                                                ; End: cHead-1 is the last
                                                ; proven line's start, the
                                                ; top line sits linesVis back
                                         mov si,cHead
                                         sub si,linesVis
                                         and si,CACHE_MSK
                                         shl si,2
                                         POS2CUR cache,si,ax    ; 3.64: the
                                                                ; fold (3.56's
                                                                ; dword load)
                                         .else
                                         CLR32 curPos ; the target fits the screen
                                         .endif
                                         call SeekSoft
                                        .endif
                                        mov al,1
@@gn:
                                .else
                                        xor al,al
                                .endif
                        .endif
                .else
                        xor al,al       ; 2.02g (fix 232): Ctrl+G/Alt+G
                .endif
        .case 15h                       ; 2.02g (fix 231): bookmarks need a
                .if (al==19h && isFile) ; seekable file - GoLine's walk reads
                        call SetBm      ; through RdLine, and on a pipe that
                        xor al,al       ; CONSUMES the stream (curPos=0 does
                .elseif (al==0 && isFile) ; not rewind it): Ctrl+Y+Alt+Y ate
                        call GotoBm     ; up to curLine lines and desynced
                                        ; the frontier from the ring. 3.00
                                        ; (263): GotoBm RETURNS the repaint
                                        ; flag - AL=1 only when it really
                                        ; repositioned (a no-op bookmark
                                        ; jump repainted the same view).
                                        ; STDIN answers AL=0 (no repaint)
                .else
                        xor al,al       ; 2.02g (fix 232): plain Y etc.
                .endif
        .case 23h
                .if (al==0 && isFile)   ; hex view needs a seekable file
                        xor hexMode,1
                        mov vcValid,0
                        CLR32 curLine
                        mov hPos,0
                        CLR32 curPos
                        mov cCnt,0
                        mov al,1
                .else
                        xor al,al       ; 2.02g (fix 232): plain H/Ctrl+H
                .endif
        .case 3Dh
                .if (srValid)
                        mov srBack,0
                        call DoSearch
                .endif
        .case 43h
                .if (srValid)
                        mov srBack,1
                        call DoSearch
                .endif
        .case 11h                       ; 2.02: 'W' toggles word wrap
                .if (al==57h || al==77h)
                        xor al,al               ; 2.02g (fix 232): default is
                        .if (!hexMode)          ; no repaint. Fix 233: wrap
                                xor wrapOn,1    ; has no effect on a hex
                                mov cfValid,0
                                mov vcValid,0   ; dump - 2.02 re-scanned the
                                mov hPos,0      ; WHOLE file (CountLines)
                                mov cCnt,0      ; for a toggle that changes
                                CLR32 curPos    ; nothing on screen. 3.00
                                call SeekSoft   ; (270): no recount - totLines
                                .if (isFile)    ; only grows on PROVEN lines,
                                        CLR32 totLines  ; so it is dropped and
                                        mov eofSeen,0   ; rediscovered by the
                                        CLR32 curLine   ; reads (curLine=0 is
                                .else           ; exact there). 3.76 FIX: STDIN
                                        GET32 totLines,ax,dx    ; can NOT go to
                                        CLAMP32 @@wcl,ringN     ; line 0 - the ring
@@wcl:                          SET32 curLine,ax,dx     ; holds only the LAST
                                .endif          ; ringN lines, so curLine=0
                                mov al,1        ; painted overwritten-slot
                        .endif                  ; garbage with wrong numbers
                                                ; (the 231 desync class) until
                                                ; the frontier: land on the
                                                ; OLDEST KEPT line instead
                                                ; (Home's idiom). eofSeen stays -
                                                ; totLines is untouched-final;
                                                ; rows parsed after the toggle
                                                ; count as VISUAL rows (wrap
                                                ; caps each stored row at the
                                                ; width) - the honest counting
                                                ; a pipe allows
                .else
                        xor al,al       ; 2.02g (fix 232): Ctrl+W/Alt+W
                .endif
        .default
                xor al,al               ; unknown key: no repaint (fix 32)
        .endsw
        or moved,al
        jz @@lp                         ; fix 17: nothing changed -> no repaint
        ; 3.43 KEY-REPEAT COALESCE: the BIOS ring holds up to 15 keys and
        ; typematic repeats queue faster than the paint - the old code
        ; painted PER QUEUED KEY (a held Down = 22-row slide + bar + status
        ; each, a held PgDn = 23 ScrDn calls + a FULL 23-row repaint each,
        ; held Left/Right = a whole-page repaint per column): holding a key
        ; scrolled at PAINT speed, and on an 8088 the paint dominates.
        ; Drain the repeats of THIS scan code first: the same handler runs
        ; again (repCnt counts the popped repeats) and ONE paint covers the
        ; whole burst. The peek only defers the paint while the ring's HEAD
        ; is literally this key - any other key (or an empty ring) paints
        ; immediately, so dialogs, pop-ups and ESC behave exactly as before.
        ; KeyAvail's ZF rides head==tail (fix 151's 0:41Ah addressing); its
        ; AX word is read BEFORE the test but is only compared when the
        ; ring is NOT empty, so a stale empty-ring word can never pop.
        ; 3.57: the @@coal entry label had no jump targets left (the
        ; block is a fall-through from the "or moved,al / jz @@lp"
        ; above) - removed, the last unreferenced label of the image.
        KeyAvail                        ; ZF=1: BIOS ring empty: paint now
        jz @@paint
        cmp ah,keyScan                  ; the queued key is the SAME key?
        jne @@paint                     ; no: paint, let the next pass take it
        inc repCnt                      ; count the deferred repaint
        call ReadKey                    ; pop the repeat (the ring can not
        jmp @@got                       ; have emptied - no other consumer)
@@paint:mov al,keyScan
        cmp repCnt,0                    ; N repeats were drained?
        mov repCnt,0                    ; reset for the next burst (MOV
        jne @@full                      ; preserves CMP's flags)
        .if (al==48h)
                call DrwUp1             ; single line up: scroll + 1 row
        .elseif (al==50h)
                call DrwDn1             ; single line down: scroll + 1 row
        .else
                call Draw               ; page/Home/End/popups: full repaint
        .endif
        jmp @@lp
@@full: call Draw                       ; N moves: ONE full repaint - the
                                ; view cache rode vcTop through the
                                ; ScrUp/ScrDn loop, so this is a
                                ; RingPaint (zero re-parses) on the
                                ; hot path, and HexDraw once for a
                                ; hex burst (it seeks per row)
        jmp @@lp
@@quitmain:
        ret
Main endp

;------------------------------------------------------------------------------
; MousePoll - poll INT 33h and act on the wheel, the right button and
; left clicks on the scrollbar. Called from the main idle loop so the
; mouse keeps working while 4VIEW waits for keys.
; 3.43: the scrollbar waits DRAG-AWARE - the thumb follows the mouse
; while the button is held (the wait loop re-runs the click mapping on
; a row change, clamped to 0..linesVis-1) and SLEEPS in hlt instead of
; spinning: the packet's own IRQ12/IRQ4 wake serves it at once, the
; 18.2 Hz timer tick keeps the loop alive (a pure polled driver rides
; the tick), and holding the button no longer burns a full core.
; FIX 52: CuteMouse reports wheel up as the middle button (bit 2) and
; wheel down as MIDDLE+RIGHT (mask 6). 1.05 tested bit 2 first, so the
; wheel down was caught by the wheel-up branch and scrolled UP. Mask 6
; is tested first; the right button alone scrolls one line down (the
; old "middle" test was dead code: bit 2 never reached it).
;------------------------------------------------------------------------------
MousePoll proc
        mov ax,3
        int 33h                         ; BX buttons, CX x*8, DX y*8
        mov al,bl
        and al,6
        cmp al,6                        ; middle+right together = wheel down
        je @@wdn
        test bl,4                       ; middle alone = wheel up
        jnz @@wup
        test bl,2                       ; right alone: one line down
        jnz @@wdn
        test bl,1                       ; left click on scrollbar (fix 109)
        jz @@done
        shr cx,3                        ; /8 -> column (SMART.INC: ONE imm8
        shr dx,3                        ; /8 -> row - shift on the 386; the
                                        ; 8086 expands each into three 1-bit
                                        ; shifts - ~4x faster than the old
                                        ; mov cl,3/shr x,cl pairs, fix 216's
                                        ; measurement)
        movzx   ax, byte ptr scrCols    ; 3.23: the scrollbar column is scrCols-2
        SUB2 ax                 ; - 3.64: SMART.INC, the last mov/xor
                                ; pair the 3.62/3.63 sweeps missed
                                ; (byte-identical on both builds: the
                                ; 8086 keeps mov al/xor ah, the 386
                                ; the same-size movzx)
        shl ax,3                ; 3.62: smart.inc encapsulates the CPU
                                ; split the 3.58 pair kept manual - ONE
                                ; imm8 shift on 386+, three 1-bit shifts
                                ; on the 8086 (byte-identical to the old
                                ; if USE386 branches)
                                ; AX = (scrCols-2)*8 - the column in mouse
        .if (cx==ax && dx>=1 && dx<=linesVis && isFile)
                                        ; the thumb needs a seekable file:
                                        ; a pipe has no line N (fix 50)
                dec dx                  ; thumb row 0..LINES_VIS-1
                mov bx,dx               ; BX = clicked row (kept for both
                                        ; branches now - the 2.02 text
                                        ; path reloaded it from DX after
                                        ; the travel clobbered it)
                mov dragRow,dl          ; 3.43: park it - the drag wait
                                        ; repaints on a row change
@@drag:         .if (hexMode)           ; fix 177: the thumb maps hex ROWS;
                                        ; no text walk - HexDraw seeks per
                                        ; row, so the jump is free. The
                                        ; drag re-enters HERE with BX =
                                        ; the clamped 0-based row
                        HEXROWS         ; DX:AX = hex rows (2.10/246)
                        test dx,dx
                        jnz @@hcl       ; > 65535 rows: travel exists
                        cmp ax,linesVis
                        jbe @@wr        ; dump fits: no travel - 3.43
                                        ; waits for the release here
                                        ; (the old exit to @@done came
                                        ; back through Main's poll every
                                        ; tick; the wait loop is the same
                                        ; result in one path)
@@hcl:                  sub ax,linesVis
                        sbb dx,0        ; DX:AX = travel = rows - 23
                        MAPROW          ; 2.10 (248): DX:AX = row*travel/22
                                        ; EXACTLY - the 3-word product and
                                        ; two DIV r16 replace the 16-bit
                                        ; mul/div, whose product wrapped
                                        ; on dumps over 4 MB
                        SET32 curLine,ax,dx
                        call Draw
                .else
                        GET32 totLines,ax,dx
                        test dx,dx        ; 2.10 (243): the 32-bit pair test
                        jnz @@mcl         ; keeps the "whole file on screen"
                        cmp ax,linesVis   ; unsigned early exit (0 lines or
                        jbe @@wr          ; no travel: wait, see above)
@@mcl:                  sub ax,linesVis
                        sbb dx,0          ; DX:AX = travel = tot - 23
                        MAPROW            ; 2.10 (248): the exact inverse of
                                          ; DrwBar (see the macro) - MUL/DIV
                                          ; stay out of the source: variable
                                          ; divisor, once per click (fix
                                          ; 147's invariant note rides along:
                                          ; row <= 22 puts the line at tot-23
                                          ; at most, always < totLines)
                        SET32 curLine,ax,dx
                        GET32 curLine,cx,si ; 3.31: GoLine walks the caller's
                        call GoLine         ; count pair (CX/SI are free here)
                        call Draw
                .endif
@@wr:           KeyAvail              ; ESC/keys abort the wait if the
                jnz @@wrdone          ; button sticks (BIOS ring, 25)
                int 28h               ; DOS idle (26)
                hlt                   ; 3.43: SLEEP - the drag wait used to
                                      ; spin at 100% CPU (button state
                                      ; rides the driver, not IRQ1, so the
                                      ; 2.02 loop could not halt); the
                                      ; packet's own IRQ12/4 wakes it the
                                      ; instant a button or a move packet
                                      ; lands, and the timer tick keeps it
                                      ; at 18.2 Hz for INT 28h/TSRs. IF=1
                                      ; invariant: never cli here
dwke:           mov ax,3              ; 3.45: labeled HLT wake path - the
                                      ; packet's IRQ12/4 or the timer tick
                                      ; resumes HERE; SMARTPP's P13 treats
                                      ; hlt as a terminator and DELETED the
                                      ; unlabeled fall-through: the release
                                      ; (test bl,1/jz @@wrdone) was never
                                      ; seen and garbage DX fed the row
                                      ; mapping below
                int 33h
                test bl,1
                jz @@wrdone           ; released (the 2.02 polarity stays:
                                      ; exit on release, no auto-repeat,
                                      ; no hang if released mid-Draw)
                ; 3.43 DRAG: the thumb follows the mouse - re-run the
                ; click mapping when the row changed. CLAMP first: the
                ; click guard only ever took dx 1..linesVis, a drag can
                ; leave the bar (the title row above, the status row or
                ; off-screen below) and an unclamped row would feed the
                ; MAPROW quotient past the file's end (row > linesVis-1
                ; maps to a line past tot-linesVis).
                shr dx,3              ; /8 -> row (SMART.INC: one imm8 shift
                                      ; on the 386, three 1-bit shifts on
                                      ; the 8086 - ~4x faster than the old
                                      ; mov cl,3/shr dx,cl pair)
                dec dx                ; 0-based
                jns @@dgc
                xor dx,dx             ; above the bar: first thumb row
                jmp @@dg2
@@dgc:          cmp dx,linesVis
                jb @@dg2
                mov dx,linesVis
                dec dx                ; below the bar: last thumb row
@@dg2:          cmp dl,dragRow
                je @@wr               ; same row: keep waiting
                mov dragRow,dl        ; park the new row and re-jump:
                mov bx,dx             ; BX = the mapping's R (row)
                jmp @@drag
@@wrdone:
        .endif
@@done: ret
@@wup:  call ScrUp
        test al,al
        jz @@done
        call DrwUp1                     ; one line: partial repaint
        jmp @@done
@@wdn:  call ScrDn
        test al,al
        jz @@done
        call DrwDn1
        jmp @@done
MousePoll endp

;------------------------------------------------------------------------------
; ReadKey - AX = keystroke (AL=ASCII, AH=scan) taken straight from the
; BIOS ring at 0040h, exactly what INT 16h AX=00h returned (fix 25).
; Waits here while the ring is empty and executes INT 28h on every poll
; so TSRs and multitaskers can run (fix 26); with a key already queued
; it is taken immediately, without an idle call. Used by the pop-ups.
;------------------------------------------------------------------------------
ReadKey proc
        push ds, bx                     ; SMART.INC multi push
        mov ax,0040h
        mov ds,ax
@@rk:   mov bx,ds:[001Ah]               ; ring head
        cmp bx,ds:[001Ch]               ; head == tail: ring empty
        jnz @F                          ; 2.14 (262): a key waits: take it.
                                ; The 2.12/2.13 ".break .ifnz" emitted the
                                ; INVERSE jump under SMART.INC v3.x and
                                ; consumed a phantom word with the ring
                                ; empty (the 2.13 freeze; the pop-ups all
                                ; ride this proc). The raw jnz rides
                                ; __Jcc, whose polarity is always right.
        int 28h                         ; idle call is needed (fix 26)
        hlt                             ; 3.41: SLEEP like Main's 3.39 poll -
                                        ; the pop-up wait used to spin INT 28h
                                        ; at 100% CPU; the halt ends on the
                                        ; key's own IRQ1 (the BIOS handler's
                                        ; IRET returns past it) and the timer
                                        ; tick keeps INT 28h at 18.2 Hz for
                                        ; TSRs. IF=1 invariant: no cli anywhere
rwke:   jmp @@rk                        ; 3.45: labeled HLT wake path - the
                                        ; CPU resumes HERE (key IRQ1 or
                                        ; timer tick); SMARTPP's P13 treats
                                        ; hlt as a terminator and DELETED
                                        ; this jump: a timer-tick wake then
                                        ; popped a PHANTOM key from an empty
                                        ; ring (the exact 2.13-freeze class)
@@:     mov ax,[bx]                     ; the queued keystroke word
        ADD2 bx
        cmp bx,003Eh                    ; past the end of the ring?
        jb @F
        mov bx,001Eh                    ; wrap around to the ring start
@@:     mov ds:[001Ah],bx               ; advance the head
        pop bx, ds                     ; SMART.INC multi pop
        ret
ReadKey endp

;------------------------------------------------------------------------------
; ScrUp - one line back: cache hit walks the cache; cache miss rescans
; exactly from a safe distance and rebuilds the cache.
; Returns AL=1 if the view moved, AL=0 if nothing changed (fix 17).
; The re-anchoring goes through SeekSoft (fix 48): staying inside the
; buffered block costs no DOS call at all.
;------------------------------------------------------------------------------
ScrUp proc
        xor al,al
        .if (hexMode)                  ; fix 177: hex rows, not text lines -
                mov ax,word ptr curLine        ; 2.00 ran the TEXT cache logic on a
                or ax,word ptr curLine+2       ; row index (and DrwUp1 then moved
                jz @@hx0                       ; it a SECOND time via HexUp1);
                DEC32 curLine                  ; 2.10 (243): the 32-bit pair test
                mov al,1                       ; and DEC32 replace the 16-bit
@@hx0:   ret                              ; ".if (curLine) / dec"
        .endif
        mov ax,word ptr curLine
        or ax,word ptr curLine+2
        jnz @@goon                     ; on the first line already (243:
        ret                            ; the pair test replaces the
@@goon:                                ; 16-bit .if (curLine==0))
        .if (!isFile)
                ; STDIN (fix 85): the ring holds the last ringN lines
                ; (64 near since 3.17, up to 2048 far since 3.76 - the
                ; "46" was the 2.x ring) - Up/PgUp/wheel-up work inside
                ; that window with ZERO I/O (the lines are already in
                ; memory); a pipe cannot rewind any further, that is the
                ; honest limit
                GET32 totLines,ax,dx
                test dx,dx               ; 2.10 (243): the pair compare -
                jnz @@sgc              ; totLines > 65535 means the ring
                cmp ax,ringN           ; base is below curLine for sure
                jbe @@sgo              ; fewer than ringN lines: all held
@@sgc:          sub ax,ringN           ; oldest line still in the ring
                sbb dx,0
                cmp dx,word ptr curLine+2
                jb @@sgo               ; above it: the move is safe
                ja @@sr                ; (the 32-bit unsigned compare,
                cmp ax,word ptr curLine ; equality = at the ring base)
                jb @@sgo
@@sr:           ret                     ; at the ring base: no move
@@sgo:          DEC32 curLine
                mov al,1
                ret
        .endif
        .if (cCnt)
                ; 3.20: VALIDATE the fetch. vPos[curLine-1] is trusted
                ; only when its tag matches: the End/Goto walks note
                ; EVERY line, so slot(L) can hold a later note for L+64k
                ; (3.19's "the frontier is < curLine+linesVis+64" bound
                ; holds for the frontier notes only, not for the walks -
                ; the probe's End+Up x43/x45 and Goto+Up x70 caught it).
                mov ax,word ptr curLine
                mov dx,word ptr curLine+2
                sub ax,1
                sbb dx,0                ; DX:AX = curLine-1 (the new top)
                mov si,ax
                and si,VPOSN-1
                shl si,2
                cmp word ptr vTag[si],ax
                jne @@upslow
                cmp word ptr vTag[si+2],dx
                jne @@upslow
                DEC32 curLine
                dec cCnt                ; outer .if (cCnt) guarantees >0
                dec cHead
                and cHead,CACHE_MSK     ; pop the top entry (ring, 100)
                mov bx,si               ; BX = ((curLine-1) mod 64)*4
                POS2CUR vPos,bx,dx      ; 3.64: the fold (3.53's one
                                        ; dword load/store; SET32's
                                        ; pair was the 8086 tail)
                call SeekSoft           ; inside the block: no DOS (fix 48)
                mov al,1
                ret
@@upslow:
                ; 3.20: the slot is aliased: fall to the exact rescan -
                ; but tmpPos must be the TOP's start: re-anchor first.
                ; The top's own slot is validated too: fresh = fetch it;
                ; stale = a GoLine walk (exact, heals the tags below).
                mov bx,word ptr curLine
                mov ax,bx
                mov dx,word ptr curLine+2
                and bx,VPOSN-1
                shl bx,2
                cmp word ptr vTag[bx],ax
                jne @@upgo
                cmp word ptr vTag[bx+2],dx
                jne @@upgo
                POS2CUR vPos,bx,ax      ; 3.64: the fold (3.53's dword
                                        ; top fetch; AX was the 8086
                                        ; high scratch)
                jmp @@upres
@@upgo:         push cx                 ; PgUp/PgDn count their loop in CX
                GET32 curLine,cx,si
                call GoLine
                pop cx
                mov vcValid,0           ; 3.50: GoLine rebuilt tags; do not
                                        ; inherit a partial ring depth from a
                                        ; prior End/Goto that left mixed notes
@@upres:
        .endif

        ; --- slow path: exact rescan (fix 8) ---
        SAVEPOS tmpPos
        SET32 backAmt,512,0
@@again:
        ; curPos = tmpPos - backAmt  (saturate at 0)
        GET32 tmpPos,ax,dx
        sub ax,word ptr backAmt
        sbb dx,word ptr backAmt+2
        jnc @@nob
        xor ax,ax
        xor dx,dx
@@nob:  SET32 curPos,ax,dx
        call SeekSoft                   ; usually still inside the block (48)
        .if (word ptr curPos || word ptr curPos+2)
                call RdLine             ; drop the partial line (fix 43:
        .endif                          ; RdLine stops at CR/LF exactly
                                        ; like the viewer's lines)
        xor di,di                       ; lines scanned
        mov ax,word ptr curPos          ; 3.49: the stall checkpoint = the
        mov word ptr scMark,ax          ; first scan line's start (the drop
        mov ax,word ptr curPos+2        ; materialized it); the watchdog
        mov word ptr scMark+2,ax        ; compares every 8192 lines
@@scan: ; until curPos >= tmpPos
        GET32 curPos,ax,dx
        cmp dx,word ptr tmpPos+2
        ja @@scanend
        jb @@doit
        cmp ax,word ptr tmpPos
        jae @@scanend
@@doit: call CachePos
        call RdLine
        test al,al
        jz @@scanend                    ; EOF safety
        inc di
        ; 3.49: ESC poll every 16 lines (WalkMax's convention): a long
        ; HONEST scan - the BOF pass of a view whose previous line
        ; exceeds the 4096 doubling cap - must stay interruptible.
        test di,0Fh
        jnz @@wdog
        KeyAvail
        jz @@wdog
        cmp ax,011Bh
        jne @@wdog
        EatEsc
        jmp @@scanout
@@wdog: ; 3.49: PROGRESS WATCHDOG (replaces the 3.12 fixed 8000 cap).
        ; The cap aborted HONEST scans: with a >4 KiB line above the
        ; view, every 512..4096-back pass drops PAST tmpPos (0 lines:
        ; the drop eats the rest of that line and lands on/after the
        ; target), and the BOF pass then walks > 8000 lines. di=8000
        ; fed @@moved, which landed the 8000th scanned line LABELED
        ; curLine-1: a ~1000-line desync plus 64 vPos slots poisoned
        ; under valid tags - the view jumps, the status lies, later
        ; PgUps fetch the poison (the "PgUp se queda clavado" report).
        ; RdLine always advances curPos >= 1 byte per line, so a STALLED
        ; scan is the only pathology worth capping: every 8192 lines
        ; compare curPos with the checkpoint; zero progress = stuck.
        test di,1FFFh                   ; every 8192 scanned lines
        jnz @@scan                      ; 3.57: test - mov ax,di/and ax,1FFFh
                                        ; recomputed the mask through AX (the
                                        ; WalkMax/DoSearch polls' one-form)
        mov ax,word ptr curPos          ; zero progress since scMark?
        cmp ax,word ptr scMark
        jne @@scmk
        mov ax,word ptr curPos+2
        cmp ax,word ptr scMark+2
        jne @@scmk
        jmp @@scanout                   ; stuck: do not claim a landing
@@scmk: mov ax,word ptr curPos          ; the checkpoint rides the scan
        mov word ptr scMark,ax
        mov ax,word ptr curPos+2
        mov word ptr scMark+2,ax
        jmp @@scan
@@scanend:
        test di,di
        jnz @@moved
        ; 3.12: MUST NOT loop forever. Old path doubled backAmt then
        ; @@from0 (backAmt=tmpPos) and, if the rescan still found 0 lines
        ; (seek failure after End, overflow to 0), retried forever.
        mov ax,word ptr backAmt+2
        test ax,ax
        jnz @@trybof
        cmp word ptr backAmt,4096
        jae @@trybof
        shl word ptr backAmt,1
        rcl word ptr backAmt+2,1
        mov ax,word ptr backAmt
        or ax,word ptr backAmt+2
        jz @@trybof                     ; overflowed to 0
        jmp @@again
@@trybof:
        mov ax,word ptr backAmt
        cmp ax,word ptr tmpPos
        jne @@setbof
        mov ax,word ptr backAmt+2
        cmp ax,word ptr tmpPos+2
        je @@giveup                     ; already tried BOF once
@@setbof:
        CPY32 backAmt,tmpPos
        jmp @@again
@@giveup:
@@scanout:                              ; 3.49: the scan stopped BELOW tmpPos
        ; (ESC, the stall watchdog or the 3.12 give-up after a failed
        ; BOF pass - 3.57: ONE tail for both, the two 4-instruction
        ; RESTPOS/SeekSoft/xor/ret copies were back to back): the last
        ; scanned line is NOT curLine-1 - its number is unknown.
        ; Restore the anchor and report no move. The ring keeps the
        ; scanned starts (harmless: every fetch validates the tag) and
        ; cCnt stays honest (the pushes were real lines).
        RESTPOS tmpPos
        call SeekSoft
        xor al,al
        ret
@@moved:
        ; 3.49: CLAIM the landing only when the scan REACHED tmpPos
        ; (curPos >= tmpPos: the last scanned line IS curLine-1). The
        ; EOF-break (error-as-EOF, 112) and the aborts above leave curPos
        ; BELOW tmpPos: the last scanned line is DEEPER than one line up
        ; and its absolute number is unknown - the old code still landed
        ; it labeled curLine-1 (the desync class).
        mov ax,word ptr curPos+2
        cmp ax,word ptr tmpPos+2
        jb @@scanout
        ja @@mvok
        mov ax,word ptr curPos
        cmp ax,word ptr tmpPos
        jb @@scanout
@@mvok: DEC32 curLine                   ; rescan lands exactly one line up:
                                        ; the last cached entry IS line A-1
                                        ; (243: DEC32 - one 16-bit DEC
                                        ; wrapped curLine's low word of 0)
        ; curPos = last cached line start (the new current line)
        dec cHead
        and cHead,CACHE_MSK             ; the ring's top entry (100)
        mov bx,cHead
        shl bx,2
        POS2CUR cache,bx,dx     ; 3.64: the fold (3.54's dword ring
                                ; pop; SET32's pair was the 8086 tail)
        .if (cCnt)                      ; 3.50: never underflow ring depth
                dec cCnt                ; drop it: last entry must again be
        .endif
        call SeekSoft                   ; the line BEFORE curLine (ScrDn rule)
        ; 3.48: NOTE THE SCAN WINDOW. The rescan just parsed the DI lines
        ; above the landing (the 512-back window) and the ring holds their
        ; starts in scan order: after the pop, cache[cHead] = the landing,
        ; cache[cHead-k] = landing-k. WITHOUT notes the PgUp burst re-scanned
        ; PER ROW once it left the paint-noted neighborhood: the burst's own
        ; note covers slot(curLine) but the NEXT row validates slot(curLine-1)
        ; - only the paints (which note the view BELOW the top) ever wrote
        ; there, and their notes are aliased away after two bursts. ~23
        ; 512-back rescans (~300 parses) per page. Noting the window makes
        ; the chain self-sustaining: each rescan pre-notes the next ~12
        ; rows, so the rescan settles at ~1 per 13 rows - in-block, zero
        ; DOS after the SEEKBACK fix. DI = the scanned count (SeekSoft
        ; preserves it); CX must survive (the PgUp loop's counter, fix 117);
        ; AX/DX/SI/BX are scratch in this path. The tags are the ABSOLUTE
        ; lines landing-DI..landing (the landing itself included - the
        ; PgUp loop's note re-notes its slot right after, same value);
        ; sub before AND wraps the 32-bit pair and the ring index exactly.
        test di,di
        jz @@mnn                        ; a doubling pass found no lines
        ; 3.49: CLAMP the walk to the ring (64 entries). With the cap
        ; gone a BOF pass can scan the whole file (di > 64): entries
        ; deeper than 64 are stale pushes, and a 65535+ line scan would
        ; wrap DI. The last write per slot is the SMALLEST back (the
        ; walk climbs tags and descends the ring in lockstep), so the
        ; clamped window lands the same clean notes the aliased full
        ; walk converged to - at 64 iterations worst case.
        cmp di,CACHE_SZ
        jbe @@mnok
        mov di,CACHE_SZ
@@mnok: mov ax,word ptr curLine         ; nothing parsed, nothing to note
        mov dx,word ptr curLine+2
        dec di                          ; DI = the steps below the landing
        sub ax,di                       ; low(the deepest scanned line)
        sbb dx,0                        ; AX:DX = its ABSOLUTE number
        mov si,cHead
        sub si,di                       ; entry(the deepest): sub before
        and si,CACHE_MSK                ; AND wraps the ring exactly
        shl si,2
        mov bx,ax                       ; slot(the deepest): the low word's
        and bx,VPOSN-1                  ; low 6 bits are the slot for ANY
        shl bx,2                        ; 32-bit line (64 divides 65536)
@@mn:   push ax                         ; the tag low parks on the stack
        if USE386
        mov eax,dword ptr cache[si]     ; 3.53: one dword start -> vPos
        mov dword ptr vPos[bx],eax
        else
        mov ax,word ptr cache[si]       ; while the start is copied
        mov word ptr vPos[bx],ax
        mov ax,word ptr cache[si+2]
        mov word ptr vPos[bx+2],ax
        endif
        pop ax
        mov word ptr vTag[bx],ax
        mov word ptr vTag[bx+2],dx
        add ax,1                        ; the tag climbs toward the landing
        adc dx,0
        add si,4
        cmp si,CACHE_SZ*4
        jb @@mn2
        xor si,si
@@mn2:  add bx,4                        ; the slot walk CAN wrap (the window
        cmp bx,VPOSN*4                  ; spans up to linesVis slots)
        jb @@mn3
        xor bx,bx
@@mn3:  dec di
        jnz @@mn
@@mnn:  mov al,1
        ret
ScrUp endp

;------------------------------------------------------------------------------
; ScrDn - one line forward.
; File mode: the totLines limit decides (EOF check inside RdLine).
; STDIN mode (fix 50): the pipe length is unknown, so NO limit check
; runs - RdLine's EOF decides - and every line read is appended to the
; ring so the view can be repainted without re-reading the pipe. The
; totLines estimate grows to curLine+LINES_VIS (lines known to exist);
; 2.10 (fix 243): no saturation any more - curLine is 32-bit and the
; EOF (RdLine's AL=0) bounds every advance, so the "65.535 top lines"
; wrap guards are proven dead and removed.
; Returns AL=1 if the view moved, AL=0 if nothing changed (fix 17).
;------------------------------------------------------------------------------
ScrDn proc
        xor al,al
        .if (hexMode)                  ; fix 177: EOF is fileSize, not
                if USE386              ; totLines - 2.00 blocked a binary's
                mov     eax,dword ptr curLine  ; hex view at its TEXT line count.
                movzx   edx,word ptr linesVis
                add     eax,edx                ; 2.10 (243): the 2.02 "jc @@s"
                cmp     eax,10000000h  ; 2.13 (258): the 2.12 removal was
                jae     @@s            ; wrong about the SHIFT: at
                shl     eax,4          ; curLine+23 == 2^28 the shl x16
                cmp     eax,dword ptr fileSize ; wraps to 2^32 = 0, EOF
                jae     @@s                    ; reads as "advance" and a
                                       ; 4 GB-16 dump pages forever
                else
                GET32 curLine,ax,dx      ; 2.10 (247): the x16 rides the
                                         ; PAIR - four shl/rcl steps
                add ax,linesVis               ; (FastMul 16 retired here: its
                adc dx,0                       ; contract multiplies the 16-bit
                cmp     dx,1000h       ; 2.13 (258): the same 2^28 cap -
                jae     @@s            ; the shl chain wraps the 0100h
                                        ; bit to 0 at exactly 2^28
                shl ax,1                       ; AX and would have truncated the
                rcl dx,1                       ; high word of curLine; BX and CX
                shl ax,1                       ; stay untouched on both builds -
                rcl dx,1                       ; fix 191's contract (Main's PgDn
                shl ax,1                       ; counts the loop in CX) holds;
                rcl dx,1                       ; 2.00's "mov cx,16" reset it and
                shl ax,1                       ; PgDn hung (fix 190))
                rcl dx,1
                cmp dx,word ptr fileSize+2     ; the 2.02 bound test, now on
                ja @@s                         ; the 32-bit pair
                jb @@hdn
                cmp ax,word ptr fileSize
                jae @@s
                @@hdn:
                endif
                INC32 curLine
                mov al,1
                ret
        .endif
        .if (isFile)
                ; 3.00: DISCOVERY AT THE FRONTIER. The old gate stopped
                ; every advance at totLines-23 because totLines was the
                ; pre-scan's final count; now totLines is "discovered so
                ; far" and the frontier read IS the discovery - file
                ; mode scrolls like STDIN always did, reading only the
                ; line the screen needs. The gate survives ONLY for the
                ; known end (eofSeen): the bottom line's consume read
                ; would return AL=0 there anyway, but skipping it keeps
                ; the cache free of past-EOF entries.
                .if (eofSeen)
                        GET32 curLine,ax,dx
                        add ax,linesVis        ; 2.10 (243): the "wrapped:
                        adc dx,0                ; at the end" jc is dead -
                                                ; curLine <= totLines-23
                                                ; keeps the add < 2^32
                        cmp dx,word ptr totLines+2      ; unsigned: bottom
                        ja @@s                  ; reached (fix 23, the
                        jb @@sdn                ; 32-bit form)
                        cmp ax,word ptr totLines
                        jae @@s
                .endif
@@sdn:          ; 3.19 FIX (Down/PgDn drew a page below the status):
                ; the consume must parse the TRUE frontier line
                ; (curLine+linesVis - the line below the view), not
                ; "whatever curPos holds". 3.20: the anchor is VALIDATED
                ; (vTag): the walks note every line and alias the 64-entry
                ; ring, so a stale slot would consume a FOREIGN line. The
                ; frontier's start is the below-line vPos entry, noted by
                ; every painter and by the post-consume note below.
                mov ax,word ptr curLine
                add ax,linesVis         ; low(the frontier line), CF
                mov dx,word ptr curLine+2
                adc dx,0
                mov si,ax
                and si,VPOSN-1
                shl si,2
                cmp word ptr vTag[si],ax
                jne @@sdnx
                cmp word ptr vTag[si+2],dx
                jne @@sdnx
                POS2CUR vPos,si,dx      ; 3.64: the fold (3.53's dword
                                        ; frontier fetch)
                call SeekSoft           ; in-block: the frontier is 1 parse
                                        ; past where the last consume ended
                jmp @@sdnc
@@sdnx:         ; 3.20: the frontier's slot is aliased. Validate the TOP:
                ; fresh = curPos = start(top), consume DOWN to the
                ; frontier (linesVis+1 lines - the same endpoint the fast
                ; path reaches); stale too = a GoLine walk to the line
                ; after the frontier (exact, heals the tags below it).
                mov ax,word ptr curLine
                mov dx,word ptr curLine+2
                mov si,ax
                and si,VPOSN-1
                shl si,2
                cmp word ptr vTag[si],ax
                jne @@sdng
                cmp word ptr vTag[si+2],dx
                jne @@sdng
                POS2CUR vPos,si,dx      ; 3.64: the fold (3.54's dword
                                        ; top fetch)
                call SeekSoft
                mov cntMode,1
                mov bp,linesVis
                inc bp                  ; consume top..frontier inclusive
@@sdnl:         CPY32 tmpPos,curPos     ; 3.24: this line's start
                call RdLine
                test al,al
                jnz @@sdlk              ; clean EOL
                cmp bp,1                ; 3.24: EOF ON the frontier (the
                jne @@sdnz              ; consume's last line) with bytes
                mov ax,word ptr curPos+2 ; eaten past its start = the
                cmp ax,word ptr tmpPos+2 ; trailing partial line: it is
                jne @@sdnp2             ; real - accept the move. Any
                mov ax,word ptr curPos   ; earlier EOF (bp>1) or a 0-byte
                cmp ax,word ptr tmpPos   ; frontier is the honest end.
                je @@sdnz
@@sdnp2:        mov cntMode,0
                jmp @@sdni              ; the partial frontier exists
@@sdlk:         dec bp
                jnz @@sdnl
                mov cntMode,0
                jmp @@sdni
@@sdnz:         mov cntMode,0
                mov eofSeen,1
                jmp @@s
@@sdng:         mov ax,word ptr curLine
                add ax,linesVis
                mov dx,word ptr curLine+2
                adc dx,0
                add ax,1
                adc dx,0                ; DX:AX = the frontier + 1
                push cx,ax,dx           ; PgUp/PgDn count their loop in CX
                mov cx,ax               ; CX:SI = the walk count (GoLine)
                mov si,dx
                call GoLine
                pop dx,ax,cx            ; target high, low, then the count
                ; 3.24: the same trailing-partial rule (see @@sdnc):
                ; GoLine breaks one line short when the frontier is the
                ; partial last line - consume-mode EOF returns AL=0 even
                ; though the line exists. DI:BP = the break line (its
                ; start was noted at vPos just before the read); if it is
                ; exactly target-1 AND curPos ate bytes past that start,
                ; the frontier exists and the move is honest. SI/BX are
                ; dead (GoLine's remaining count); CX (the PgDn loop) and
                ; AX:DX (the original test below) stay untouched.
                mov si,ax
                mov bx,dx               ; BX:SI = the target
                sub si,1
                sbb bx,0                ; BX:SI = target-1
                cmp di,si
                jne @@sdcmp             ; not one short: the old test runs
                cmp bp,bx
                jne @@sdcmp
                mov si,di
                and si,VPOSN-1
                shl si,2                ; SI = (break line mod 64)*4
                mov ax,word ptr curPos+2
                cmp ax,word ptr vPos[si+2]
                jne @@sdok              ; high differs: bytes were eaten
                mov ax,word ptr curPos
                cmp ax,word ptr vPos[si]
                je @@sdcmp              ; nothing eaten: honest end below
@@sdok:         jmp @@sdni              ; the frontier partial exists
@@sdcmp:        cmp dx,word ptr totLines+2
                jb @@sdnok
                ja @@sdnz2
                cmp ax,word ptr totLines
                jbe @@sdnok
@@sdnz2:        mov eofSeen,1           ; the walk hit EOF short of the
                jmp @@s                 ; target: no move (AL=0 at @@s)
@@sdnok:        jmp @@sdni              ; 3.20: the walk proved the frontier:
                                        ; join the INC + grow + note tail
@@sdnc:         call CachePos
                mov cntMode,1           ; 2.02d: consume-only RdLine
                CPY32 tmpPos,curPos     ; 3.24: the frontier's start
                call RdLine
                mov cntMode,0
                test al,al
                jnz @@sdni              ; clean EOL: the frontier exists
                ; 3.24 (the "</html>" report): a consume-mode EOF returns
                ; AL=0 even when the line EXISTS - the trailing partial
                ; line (a file with no final CRLF) is real. RdLine
                ; materialized curPos: bytes eaten past the frontier's
                ; start prove the line; 0 bytes = the honest end. The
                ; move joins @@sdni, whose grow lands totLines exactly on
                ; the partial (curLine+linesVis = frontier+1).
                mov ax,word ptr curPos+2
                cmp ax,word ptr tmpPos+2
                jne @@sdni              ; high differs: bytes were eaten
                mov ax,word ptr curPos
                cmp ax,word ptr tmpPos
                je @@seof               ; equal: nothing consumed
@@sdni:         INC32 curLine
                ; 3.19: note the next line's start (curPos now sits on
                ; curLine+linesVis): the anchor the NEXT Down reads, and
                ; what DrwDn1's below-line VPSTORE re-records when the
                ; paint runs. Without this a PgDn's second..23rd ScrDn
                ; anchored on a slot the painters never wrote (the view
                ; was not painted between the loop's iterations).
                ; grow the discovered total to curLine+linesVis
                GET32 curLine,ax,dx
                add ax,linesVis
                adc dx,0
                cmp dx,word ptr totLines+2
                jb @@fk
                ja @@fg1
                cmp ax,word ptr totLines
                jbe @@fk
@@fg1:          SET32 totLines,ax,dx
@@fk:           mov ax,word ptr curLine
                add ax,linesVis         ; low(the below line), CF
                mov dx,word ptr curLine+2
                adc dx,0
                mov bx,ax
                and bx,VPOSN-1
                shl bx,2                ; BX = ((curLine+linesVis) mod 64)*4
                mov word ptr vTag[bx],ax        ; 3.20: the tag first
                mov word ptr vTag[bx+2],dx      ; (VPSTORE clobbers AX)
                VPSTORE bx              ; vPos: the new below-line (curPos)
                mov al,1
                ret
@@seof:         mov eofSeen,1           ; 3.14: real EOF — total is final
                jmp @@s
        .else
                GET32 curLine,ax,dx
                add ax,linesVis
                adc dx,0
                cmp dx,word ptr totLines+2      ; the new bottom line is ALREADY
                jb @@have                       ; in the ring (an Up went there
                ja @@read                       ; first): advance without touching
                cmp ax,word ptr totLines        ; the pipe (the 32-bit compare,
                jb @@have                       ; fix 23's unsigned rule)
@@read:         mov wDest,offset lBuf   ; 3.76: parse into lBuf, RingWr ships
                call RdLine             ; the slot image - fixes 50/85's
                                        ; straight-into-slot parse rode the
                                        ; near vCache; EOF decides (the
                                        ; estimate of 1.05 froze the pipe
                                        ; after line one)
                test al,al
                jz @@seofp              ; 3.18: EOF PROVES the total final -
                                        ; the file branch sets eofSeen at
                                        ; @@seof, the pipe never did, so a
                                        ; drained pipe kept "Line N/M NN%"
                                        ; instead of 100% at the bottom (the
                                        ; original bug-5 report) and the
                                        ; gauge's eofSeen gate never opened
                inc rIdx                ; 3.76c: line j lands in slot j (the
                mov ax,rIdx             ; same slot=LINE fix as FillStdin -
                call RingWr             ; the paint reads line j from slot j)
                mov ax,ringMsk          ; rIdx walks the same discipline
                and rIdx,ax             ; (3.64: the branchless CachePos
                                        ; wrap - ringN stays a power of two,
                                        ; the mask rides RingInit since
                                        ; 3.76; the comment's mod 46 was
                                        ; the 2.x ring, 64 since 3.17)
                INC32 curLine           ; 2.10 (243): the "65.535 top lines"
                                        ; jz guard is dead - the ring and EOF
                                        ; bound every advance
                GET32 curLine,ax,dx      ; totLines estimate: grow to
                                         ; curLine+LINES_VIS (lines known
                add ax,linesVis                ; to exist so far) - the pair add
                adc dx,0                        ; keeps it exact past 65.535
                cmp dx,word ptr totLines+2
                jb @@sk                         ; only grows: the 32-bit
                ja @@sg1                        ; unsigned compare
                cmp ax,word ptr totLines
                jbe @@sk
@@sg1:          SET32 totLines,ax,dx
@@sk:           mov al,1
                ret
@@have:         INC32 curLine
                mov al,1
                ret
@@seofp:        mov eofSeen,1           ; 3.18: totLines is exact here (the
                                        ; growth above tracked every proven
                                        ; line) - mark it final and stop
                jmp @@s
        .endif
@@s:    xor al,al               ; bottom/no line: AL=0 (entry AL was
        ret                     ; clobbered - don't leak it)
ScrDn endp

;------------------------------------------------------------------------------
; DrwUp1 - paint one line UP without a full redraw: move the content
; down one row with one REP (backward, overlap-safe) and draw only the
; new top row. The new top line text is re-read from curPos (cheap:
; buffered, and the restore goes through SeekSoft, fix 48). 32-bit
; REP MOVSD on the -3 build (fix 36). With a valid view cache
; (vcTop == curLine+1, fix 64) the line is parsed into the slot the
; old bottom line just left and the cache slides up one; otherwise
; the cache is invalidated and the line goes to lBuf as before.
; vPos always gets the new top line's start, so a Down right after
; an Up is still hot.
;------------------------------------------------------------------------------
DrwUp1 proc
        .if (mPres)
                mov ax,2
                int 33h                 ; 3.43: hide the pointer for the
        .endif                          ; paint - the slide and the row
                                        ; writes under a visible sprite
                                        ; left the driver's save stale:
                                        ; the next movement restored
                                        ; pre-repaint junk (mouse trails)
        .if (hexMode)
                ; 3.44 HEX SLIDE: ScrUp already moved curLine one row up
                ; (fix 177) - slide the 22 unchanged rows DOWN in video RAM
                ; (rows 1..22 -> 2..23, backward REP, same mechanics as the
                ; text slide below) and paint ONLY the new top row. Before
                ; 3.44 this branch called HexDraw: a full 23-row repaint
                ; (23 address fields + 23x48 hex cells + 23x16 ASCII cells,
                ; a SeekSoft and a block copy each) for ONE row of change -
                ; on an 8086+CGA ~25.000 cycles and ~1.700 VRAM writes more
                ; per keypress than the text path. The 3.43 coalesce keeps
                ; the burst path on Draw (N moves = one full repaint), so
                ; this slide only runs when exactly one row moved.
                mov ax,linesVis
                dec ax
                mov cx,rowLen                   ; 3.23: stride is variable
                mul cx                          ; AX = (linesVis-1)*rowLen
                mov bx,ax
                mov si,rowLen                   ; SI = row 1 (source base)
                mov di,si
                add di,di                       ; DI = row 2 (destination)
                mov ax,vSeg
                mov es,ax
                push ds
                mov ds,ax                       ; DS=ES=video for the slide
                std                             ; rows slide down (overlap!)
                if USE386
                add si,bx
                sub si,4
                add di,bx
                sub di,4
                movzx ecx,bx
                shr ecx,2
                rep movsd
                else
                add si,bx
                SUB2 si                         ; P497 (3.29): dec/dec on
                add di,bx                       ; the 8086, the single SUB
                SUB2 di                         ; stays on the 386
                mov cx,bx
                shr cx,1
                rep movsw
                endif
                cld
                pop ds
                xor bp,bp                       ; the new top row (bp 0)
                call HexRow                     ; ES=vSeg survived the slide
                call DrwBar                     ; in ScrUp - paint only
                call DrwSt
                jmp @@msh
        .endif
        push es
        ; 3.22 FIX (same class as Init's save): the row count is
        ; computed BEFORE DS switches to the video segment. The 3.17
        ; edit read "mov ax,linesVis" AFTER "mov ds,vSeg" - the fetch
        ; rode DS=B800 (VIDEO RAM): the emulator's clean page returned
        ; 0 -> dec -> 0FFFFh -> a huge count whose slide still covered
        ; the visible rows (masked again), real DOS returned leftover
        ; video junk -> a PARTIAL slide - rows left unslid, "Up y Down
        ; dibujan mal" in real DOS. The product parks in BX for the
        ; SI/DI/count setup after the DS switch (BX is dead here: both
        ; callers and both proc bodies reload it after the scroll).
        mov ax,linesVis
        dec ax
        mov cx,rowLen                   ; 3.23: stride is variable now
        mul cx                          ; AX = (linesVis-1)*rowLen
        mov bx,ax
        ; 3.24 FIX: same DS=video fetch bug as DrwDn1 - the strides and
        ; their byte offsets load BEFORE the segment switch.
        mov si,rowLen                   ; SI = row 1 (source base)
        mov di,si
        add di,di                       ; DI = row 2 (destination base)
        mov ax,vSeg
        mov es,ax
        push ds
        mov ds,ax                       ; DS=ES=video for the scroll
        std                             ; content rows slide down (overlap!)
        if USE386
        add si,bx
        sub si,4
        add di,bx
        sub di,4
        movzx ecx,bx
        shr ecx,2
        rep movsd
        else
        add si,bx
        SUB2 si                         ; P497 (3.29): dec/dec on the 8086,
        add di,bx                       ; the single SUB stays on the 386
        SUB2 di
        mov cx,bx
        shr cx,1
        rep movsw
        endif
        cld
        pop ds
        ; fetch the new top line: RdLine advances curPos, so save it
        .if (isFile)
                SAVEPOS savPos
                mov ax,word ptr curLine
                mov dx,word ptr curLine+2
                mov bx,ax
                and bx,VPOSN-1
                shl bx,2                       ; BX = (curLine mod 64)*4: vPos
                                               ; entry (fix 64: no [DX] on 8086;
                                               ; 2.10 (243): the low word holds
                                               ; line mod 64 for ANY 32-bit line)
                mov word ptr vTag[bx],ax       ; 3.20: the tag first
                mov word ptr vTag[bx+2],dx
                VPSTORE bx
                ; fix 183's register compare, done RIGHT (2.10, fix 244):
                ; the 2.02 "ax==curLine+1" compared vcTop against the
                ; MEMORY WORD AT ADDRESS curLine+1 (the high byte of
                ; curLine glued to the low byte of totLines - the
                ; listing showed cmp ax,[curLine+1]), so this hot test
                ; never fired and every Up went cold. 3.00 (268): the
                ; pair compare rides the CMP32J macro - the vcTop
                ; loads into BX/CX are gone (flags dead after it)
                GET32 curLine,ax,dx
                add ax,1                       ; DX:AX = curLine+1
                adc dx,0
                .if (vcValid != 0)
                        ; 3.57: the no-jeL form - the macro's jeL variant
                        ; lets a HALF-EQUAL pair (high equal, low differ)
                        ; fall through into @@hot, while CMP32J's own
                        ; contract says a half-equal pair must take the
                        ; jneL (cold) path. The hot path parses the top
                        ; line into "dec vSlot" - a slot valid only when
                        ; vcTop is EXACTLY curLine+1 - so any difference
                        ; must go cold. Same 4 bytes either way.
                        CMP32J dx,ax,vcTop,@@cold
                        ; hot (the equal case falls through, 64): the new top
                        ; line takes the slot the old
                        ; bottom line (vcTop+22, slots are line mod 23) just left
                        dec vSlot                       ; slot -1, 22 <- 0FFh
                        jns @@vs                        ; (fix 122: dec/jns =
                        mov vSlot,LINES_VIS-1           ; 2 instructions less)
@@vs:
                        SLOTPTR bx,offset vCache,vSlot   ; slot*256 (AH load)
                        mov wDest,bx           ; parse the line into the slot
                        call RdLine
                        mov si,bx
                        CPY32 vcTop,curLine    ; the cache slid up one
                .else
@@cold:                 mov vcValid,0           ; the slots no longer match the
                        call RdLine             ; view: parse the top into lBuf
                        mov si,offset lBuf
                .endif
                mov wDest,offset lBuf
                RESTPOS savPos
                call SeekSoft                   ; resync: soft, no refill (fix 48)
        .else
                ; STDIN (fix 85): the new top line is already in the
                ; ring - zero reads, zero parses. 3.76: the slot stages
                ; through RingRd into lBuf (the ring lives at ringSeg,
                ; near fallback or far)
                mov bx,ringN
                MOD32 curLine                   ; 2.10 (245): DX = curLine mod
                                                ; ringN (3.64: the comment's
                                                ; "mod 46" was the 2.x ring)
                mov ax,dx
                call RingRd                     ; slot -> lBuf (SI/DX/ES kept)
                mov si,offset lBuf
        .endif
        mov di,rowLen                   ; 3.23: draw the line on row 1
        add di,2                        ; (ES=video was kept by RdLine/Seek, 38)
        call WrCntRow                   ; 3.26 FIX (the End+Up one-row lag,
                                        ; verify_8 report 7): my 3.23 edit of
                                        ; this tail DELETED the row paint -
                                        ; the slide moved the rows but row 1
                                        ; kept its stale text, so every Up
                                        ; showed the OLD top line (and the
                                        ; row below it a duplicate). SI/DI
                                        ; are ready (line / row 1): paint it
        call DrwBar
        call DrwSt
        pop es
@@msh:  .if (mPres)
                mov ax,1
                int 33h                 ; 3.43: sprite back (hide/show
        .endif                          ; balanced at both exits)
        ret
DrwUp1 endp

;------------------------------------------------------------------------------
; DrwDn1 - paint one line DOWN without a full redraw: move the content
; up one row with one REP and draw only the new bottom row.
; File mode (fix 64): with a valid cache (vcTop == curLine-1) the new
; bottom line's start comes from vPos and ONE parse fills the slot
; the old top line just left (line mod 23: 22 = -1) - 23 parses became
; 1. Cold, the 23 rows are parsed straight into the cache slots (fix
; 63) while vPos records every start, so the next Down is hot; the
; restore goes through SeekSoft either way (fix 48).
; STDIN mode (fix 50): ScrDn just appended the new bottom line to the
; ring - paint that slot, nothing is re-read from the pipe.
;------------------------------------------------------------------------------
DrwDn1 proc
        .if (mPres)
                mov ax,2
                int 33h                 ; 3.43: hide the pointer (see
        .endif                          ; DrwUp1 - same trail class)
        .if (hexMode)
                ; 3.44 HEX SLIDE (the DrwUp1 mirror): ScrDn already moved
                ; curLine one row down (fix 177) - slide the 22 unchanged
                ; rows UP (rows 2..23 -> 1..22, forward REP, same mechanics
                ; as the text slide below) and paint ONLY the new bottom
                ; row (bp = linesVis-1). ScrDn hex only moves when
                ; (curLine+linesVis)*16 < fileSize, so the painted bottom
                ; row always starts at least 16 bytes before EOF - it can
                ; never be a blank row.
                mov ax,linesVis
                dec ax
                mov cx,rowLen                   ; 3.23: stride is variable
                mul cx                          ; AX = (linesVis-1)*rowLen
                mov bx,ax
                mov di,rowLen                   ; DI = row 1 (slide dest)
                mov si,di
                add si,si                       ; SI = row 2 (slide source)
                mov ax,vSeg
                mov es,ax
                push ds
                mov ds,ax                       ; DS=ES=video for the slide
                cld                             ; rows slide up
                if USE386
                movzx ecx,bx
                shr ecx,2
                rep movsd
                else
                mov cx,bx
                shr cx,1
                rep movsw
                endif
                pop ds
                mov bp,linesVis
                dec bp                          ; bp = linesVis-1 (bottom)
                call HexRow                     ; ES=vSeg survived the slide
                call DrwBar                     ; in ScrDn - paint only
                call DrwSt
                jmp @@msh
        .endif
        push es
        ; 3.22 FIX (same class as Init's save): see DrwUp1 - the row
        ; count is computed BEFORE DS switches to the video segment
        ; (the 3.17 edit fetched linesVis through DS=B800, VIDEO RAM:
        ; zeros in the emulator masked it, real DOS junk made the
        ; slide partial). The product parks in BX.
        mov ax,linesVis
        dec ax
        mov cx,rowLen                   ; 3.23: stride is variable now
        mul cx                          ; AX = (linesVis-1)*rowLen
        mov bx,ax
        ; 3.24 FIX (my own 3.23 regression, the "rows freeze at the boot
        ; content" report): the stride loads lived AFTER "mov ds,ax" -
        ; DS=VIDEO there, so rowLen read video garbage and the slide
        ; copied nothing (the emulator's clean page masked it as a
        ; no-op; real DOS junk would sweep random bytes). The 3.22 fix
        ; already moved the COUNT before the DS switch for the same
        ; reason: every memory operand must be fetched with DS=data.
        mov di,rowLen                   ; DI = row 1 (slide destination)
        mov si,di
        add si,si                       ; SI = row 2 (slide source)
        mov ax,vSeg
        mov es,ax
        push ds
        mov ds,ax                       ; DS=ES=video for the scroll
        cld                             ; content rows slide up
        if USE386
        movzx ecx,bx
        shr ecx,2
        rep movsd
        else
        mov cx,bx
        shr cx,1
        rep movsw
        endif
        pop ds
        .if (isFile)
                ; the scan below advances curPos: save it first
                SAVEPOS savPos
                ; fix 183's register compare, done RIGHT (2.10, fix 244):
                ; "ax==curLine-1" compared vcTop against the MEMORY WORD
                ; AT ADDRESS curLine-1 (the high byte of vcTop glued to
                ; the low byte of curLine), so the hot path never fired.
                ; 3.00 (268): the pair compare rides the CMP32J macro -
                ; the vcTop loads into BX/CX are gone (flags dead after)
                GET32 curLine,ax,dx
                sub ax,1                        ; DX:AX = curLine-1
                sbb dx,0
                .if (vcValid != 0)
                        ; 3.57: the no-jeL form, like DrwUp1's - a
                        ; HALF-EQUAL pair must take the jneL (cold) path,
                        ; not fall through into @@hot (the macro's own
                        ; contract). The hot fetch below is tag-validated,
                        ; but the cold fill is the honest answer when the
                        ; cache does not hold EXACTLY this view. Same 4
                        ; bytes either way.
                        CMP32J dx,ax,vcTop,@@cold
                        ; hot (the equal case falls through, 64): vPos knows
                        ; where the new bottom
                        ; line starts - ONE parse, zero extra reads. The
                        ; new bottom (line curLine+22) lands in the slot
                        ; the old top (line curLine-1) just left: slots
                        ; are line mod 23 and 22 = -1 (mod 23)
                        mov ax,word ptr curLine
                        add ax,linesVis
                        mov dx,word ptr curLine+2
                        adc dx,0
                        sub ax,1
                        sbb dx,0                ; DX:AX = curLine+linesVis-1
                        mov si,ax
                        and si,VPOSN-1
                        shl si,2                ; vPos: bottom line (64)
                        cmp word ptr vTag[si],ax        ; 3.20: VALIDATE -
                        jne @@dn1x              ; walks alias the ring 64
                        cmp word ptr vTag[si+2],dx      ; lines apart
                        jne @@dn1x
                        POS2CUR vPos,si,ax      ; 3.64: the fold (3.56's
                                                ; dword bottom; AX was the
                                                ; 8086 high scratch)
                        call SeekSoft           ; usually inside the block
                        jmp @@dn1p
@@dn1x:                 jmp @@cold              ; 3.20: stale slot: the cold
                                                ; fill (re-anchored, below)
@@dn1p:                 ; 3.18 FIX: the parse slot is the BOTTOM LINE's
                        ; canonical slot, (curLine+linesVis-1) mod ringN -
                        ; NOT vSlot (the old top's slot). With the 3.17
                        ; ring at the compile-time LINES_VIS (48) the two
                        ; agree only when linesVis == 48: at 80x25
                        ; (linesVis 23, ring 48) the FIFO slot broke the
                        ; "line mod 48" discipline - RingPaint then read
                        ; the view from the wrong slots (rows shifted a
                        ; page, or blank) after every hot Down, and the
                        ; cache drifted further with each one. ringN >=
                        ; linesVis at every height, so the canonical slot
                        ; is always inside the ring.
                        mov bx,ringN
                        MOD32 curLine           ; DX = curLine mod ringN:
                        mov vSlot,dl            ; the TOP's slot (the
                                                ; contract DrwUp1's "dec
                                                ; vSlot" rides)
                        mov al,dl
                        add al,byte ptr linesVis
                        dec al                  ; + linesVis - 1: the bottom
                                                ; line (al < ringN+linesVis
                                                ; <= 96, no byte overflow)
                        cmp al,byte ptr ringN
                        jb @F
                        sub al,byte ptr ringN   ; one subtraction suffices
                        @@:
                        SLOTPTR bx,offset vCache,al      ; slot*256
                        mov wDest,bx           ; parse into its OWN slot
                        call RdLine
                        mov si,bx
                        ; the line below the new view (the next Down's
                        ; hot read) starts where RdLine stopped (64)
                        mov ax,word ptr curLine
                        add ax,linesVis
                        mov dx,word ptr curLine+2
                        adc dx,0
                        mov di,ax
                        and di,VPOSN-1
                        shl di,2                ; DI = the slot*4 (AX keeps
                                                ; the full low word for the
                                                ; tag - VPSTORE clobbers it)
                        mov word ptr vTag[di],ax        ; 3.20: tag first
                        mov word ptr vTag[di+2],dx
                        VPSTORE di              ; holds the paint slot
                        CPY32 vcTop,curLine    ; the cache slid down one
                                                ; (vSlot = curLine mod ringN
                                                ; is already current: set
                                                ; from the MOD32 above)
                .else
@@cold:                 ; cold: rebuild the cache for this view (fix 63)
                        ; 3.20: the fill parses from curPos - it MUST be
                        ; the TOP's start. 3.19's ScrDn leaves the reader
                        ; on the line BELOW the view, and a walk can have
                        ; aliased the top's slot: validate vPos[curLine],
                        ; both stale: a GoLine walk (exact, heals tags)
                        mov ax,word ptr curLine
                        mov dx,word ptr curLine+2
                        mov si,ax
                        and si,VPOSN-1
                        shl si,2
                        cmp word ptr vTag[si],ax
                        jne @@dn1g
                        cmp word ptr vTag[si+2],dx
                        jne @@dn1g
                        POS2CUR vPos,si,dx,LOW  ; 3.64: the fold (3.54's
                                                ; dword top fetch; LOW
                                                ; keeps the 8086 store
                                                ; order)
                        jmp @@dn1a
@@dn1g:                 push cx                 ; CX can be the PgDn loop's
                        GET32 curLine,cx,si
                        call GoLine
                        pop cx
@@dn1a:                 mov bx,ringN            ; 3.17 FIX: mod ringN (the
                        MOD32 curLine           ; ring is LINES_VIS slots,
                        mov vSlot,dl            ; see Init)
                        SLOTPTR bx,offset vCache,dl  ; slot*256 (AH/DL;
                                        ; fix 78: AL was the quotient)
                        mov ax,word ptr curLine
                        and ax,VPOSN-1
                        shl ax,2                ; vPos: row 0 (64)
                        mov di,ax               ; DI indexes (no [DX] on
                        mov cx,linesVis        ; 8086, fix 64)
                        mov dx,word ptr curLine+2 ; 3.57: the tag's high word
                                        ; is loop-invariant: RdLine preserves
                                        ; DX (uses) and nothing else in the
                                        ; loop touches it - one load out of
                                        ; the 23-row loop (-14 clocks/row on
                                        ; an 8086, -4 prefetch bytes/row on a
                                        ; 386; the adc below adds the carry).
                                        ; DrwCnt's twin loop CANNOT: its DX is
                                        ; the live vPos cursor across RdLine.
@@fl:           mov wDest,bx           ; parse row i straight into slot
                        mov ax,linesVis         ; 3.21: tag the note - the
                        sub ax,cx               ; row's absolute line is
                                                ; curLine + (linesVis-CX):
                                                ; 3.63: mov/sub replaces the
                                                ; neg/add pair - 2 instructions
                                                ; and 2 bytes less per row, same
                                                ; value and flags (dead: the add
                                                ; below re-sets them)
                        add ax,word ptr curLine ; CX counts the rows left
                        adc dx,0
                        mov word ptr vTag[di],ax
                        mov word ptr vTag[di+2],dx
                        VPSTORE di              ; vPos: row i's start (64)
                        call RdLine
                        add bx,SLOTSZ
                        cmp bx,offset vCache+LINES_VIS*SLOTSZ
                        jb @@flc                 ; fix 153: UNSIGNED by
                        mov bx,offset vCache     ; opcode - the .if only
@@flc:                                          ; compared unsigned because
                                                ; 0CA07h does not fit SWORD
                                                ; (fix 149): same bytes, any
                                                ; image layout
                        add di,4
                        and di,VPOSN*4-1              ; branchless wrap (fix 96)
                        loop @@fl
                        movzx ax,vSlot         ; AX = vSlot: the bottom (89) -
                                                ; SMART.INC: native on the 386,
                                                ; the same mov/xor pair on 8086
                        add ax,linesVis        ; vSlot + linesVis
                        dec ax                 ; -1 → bottom slot index
                        .if (ax >= ringN)              ; 3.17 FIX: mod ringN
                                sub ax,ringN
                        .endif
                        SLOTPTR si,offset vCache,al      ; slot*256 (AH/AL)
                        mov ax,word ptr curLine         ; vPos: the line below
                        add ax,linesVis        ; the view (next Down 64)
                        mov dx,word ptr curLine+2       ; 3.31: the carry is
                        adc dx,0                ; taken BEFORE the low word
                        mov di,ax               ; is reused - and the note
                        and di,VPOSN-1          ; carries its TAG now (the
                        shl di,2                ; 3.19 anchor + the 3.20 tag
                        mov word ptr vTag[di],ax ; the hot fetch validates;
                        mov word ptr vTag[di+2],dx       ; DrwCnt's fill
                        VPSTORE di              ; already wrote both)
                        CPY32 vcTop,curLine
                        mov vcValid,1
                .endif
                mov wDest,offset lBuf
                ; restore curPos and resync the buffer with it
                RESTPOS savPos
                call SeekSoft
                ; fall through: SI = the new bottom line's slot
        .else
                ; STDIN ring (fix 85): the new bottom row is line
                ; curLine+linesVis-1, already in slot
                ; (curLine+linesVis-1) mod ringN - whether ScrDn just
                ; read it at the frontier or an Up visited it before,
                ; nothing is re-read from the pipe. 2.10 (fix 245): the
                ; 16-bit ADD here wrapped above line 65.513 and put the
                ; bottom row in the WRONG ring slot on pipes that long -
                ; the pair add + MODPAIR32 is exact. 3.76: the slot
                ; stages through RingRd into lBuf
                GET32 curLine,ax,dx
                add ax,linesVis
                adc dx,0
                sub ax,1
                sbb dx,0                ; DX:AX = curLine + linesVis - 1
                mov bx,ringN
                MODPAIR32               ; DX = (curLine+linesVis-1) mod
                                        ; ringN (3.64: the comment's
                                        ; "+22 mod 46" was the fixed-23
                                        ; view of the 2.x ring)
                mov ax,dx
                call RingRd             ; slot -> lBuf (SI/DX/ES kept)
                mov si,offset lBuf
        .endif
        ; 3.17/3.23: bottom content row = linesVis * rowLen + 2
        mov ax,linesVis
        mov cx,rowLen
        mul cx
        ADD2 ax                         ; 3.32: the ADD2 macro (was a
        mov di,ax                       ; hand-rolled if/else - same bytes)
        call WrCntRow
        call DrwBar
        call DrwSt
        pop es
@@msh:  .if (mPres)
                mov ax,1
                int 33h                 ; 3.43: sprite back
        .endif
        ret
DrwDn1 endp

;------------------------------------------------------------------------------
; WrCntRow - paint one line on a content row. DS:SI = slot base (lBuf
; or a merged-buffer slot: a vCache view slot or a STDIN ring slot),
; DI = byte offset of the row's column 1 in the video page (ES =
; video segment). The slot's LENGTH BYTE at slot+255 (fix 66: every
; slot is LBUFCAP chars + NUL + its length, written by every RdLine
; exit) does the whole dispatch since fix 99: avail = len - hPos is
; exactly the number of REAL chars the window can show, so the paint
; loop never probes for the NUL any more (the compare stays
; UNSIGNED, fix 93):
;   avail > visCols : the row is full - 38 unrolled pairs plus the
;                     77th char, one LODSW and six instructions per
;                     pair (fix 143; fix 99 had killed the lodsb/or/jz
;                     per byte, fix 143 kills the per-byte tests too);
;   1..visCols      : avail chars two per iteration (the odd one first,
;                     fix 120), then the pad cells in one REP STOSW
;                     (the pad count waits on the stack while LODSB
;                     runs);
;   len <= hPos     : the whole row is one REP STOSW.
; Clobbers AX CX SI DI only - DrwCnt holds its vPos cursor in DX,
; RingPaint its wrap limit there and both keep BX/BP live (fix 143
; parks BX around the paint section: the 1.14 contract stays, 99).
;------------------------------------------------------------------------------
WrCntRow proc
        mov al,byte ptr [si+255]        ; the line's length (fix 66)
        cmp al,byte ptr hPos            ; the line ends left of the window?
        jbe @@pad                       ; UNSIGNED (fix 93: the 1.10 .if
                                        ; was SIGNED - a length of 128..
                                        ; 254 read negative and every
                                        ; such line padded blank at any
                                        ; hPos, 0 included; HPOSMAX < 256,
                                        ; so the low byte decides, fix 66)
        sub al,byte ptr hPos            ; avail: real chars from the
        mov cx,visCols                  ; 3.23: window start on (99); CL =
        sub cl,al                       ; pad cells, CF=1: full row
        mov ah,ATTR_CONT
        push bx                         ; fix 191: save the caller's slot
        mov bh,ATTR_CONT                ; cursor BEFORE loading BH - fix
        jc @@full                       ; 143 placed the push one line too
                                        ; late, so every call returned with
                                        ; BX = 1Fxx: the slot cursor stuck,
                                        ; cold fills parsed rows over the
                                        ; program's own state block (the
                                        ; 1.14-1.35 builds shipped it)
        add si,hPos
        xor ch,ch                       ; 2.12 (256): xor, not mov ch,0
        push cx                         ; the pad count waits on the stack
        mov cl,al                       ; while the pairs paint
        shr cx,1                        ; pairs, CF = odd char (fix 120:
        jnc @@pe                        ; two per iteration - the 77-char
        lodsb                           ; odd char goes first
        stosw
@@pe:   jcxz @@pd                       ; a 1-char line: no pairs
        if USE386
        PADPP label byte                ; 3.00 (267): NOP pad to a 4-
        PADN = (offset PADPP - offset ORGSTART) AND 3
        PADN = (4 - PADN) AND 3         ; byte boundary - one cache
        db PADN dup(90h)                ; line per loop iteration.
                                        ; ALIGN 4 is ILLEGAL (A2189:
                                        ; .model tiny's _TEXT is BYTE-
                                        ; aligned) and ASMC's IF rejects
                                        ; $ (A2026) - even parked in an
                                        ; equ - so the count is a same-
                                        ; segment OFFSET DIFFERENCE
                                        ; instead, a true constant (the
                                        ; Init clear uses one as an
                                        ; immediate); PADN is 0..3 and
                                        ; db 0 dup() emits nothing
        endif
@@pp:   mov ax,[si]                     ; fix 161: 14 vs LODSW 16 on an
        ADD2 si                        ; 8086 (6 vs ~12 on -3): c1 -> AL,
        mov bl,ah                       ; c2 -> AH, it waits in BL
        mov ah,bh                       ; the attribute joins c1
        if USE386
        mov es:[di],ax                  ; fix 160: 5+2 vs STOSW ~11/cell
        mov es:[di+2],bx                ; 3.61: cell 2 STRAIGHT from BX -
                                        ; BL = the c2 char parked by mov
                                        ; bl,ah and BH = ATTR_CONT, so one
                                        ; store replaces the al reload and
                                        ; its own ADD2 (2 instructions per
                                        ; pair, ~3 cycles on a full page)
        lea di,[di+4]                   ; flagless advance past both cells
        dec cx                          ; fix 134: DEC/JNZ on -3 - LOOP is
        jnz @@pp                        ; 11 cycles taken on a 386, the
        else                            ; pair is 9 (and worse on 486+)
        stosw                           ; cell 1
        mov al,bl
        stosw                           ; cell 2 (AH still ATTR_CONT)
        loop @@pp
        endif
@@pd:   pop cx                          ; pad the rest (CX=0: no-op)
        mov al,' '                      ; AH already carries ATTR_CONT
        rep stosw
        pop bx
        ret
@@full: add si,hPos                     ; window start: one ADD, no walk
        mov cx,visCols                  ; 3.23: pairs + the odd last char
        shr cx,1                        ; (77: 38 pairs + 1 - CF=1 odd)
        if USE386
        PADP2 label byte                ; 3.00 (267): NOP pad to 4
        PADN = (offset PADP2 - offset ORGSTART) AND 3
        PADN = (4 - PADN) AND 3         ; (see @@pp)
        db PADN dup(90h)
        endif
@@p:    mov ax,[si]                     ; fix 161: 14 vs LODSW 16 on an
        ADD2 si                        ; 8086 (6 vs ~12 on -3). NUL probes
        mov bl,ah                       ; - the length byte already proved
        mov ah,bh                       ; these visCols chars are data (99)
        if USE386
        mov es:[di],ax                  ; fix 160: 5+2 vs STOSW ~11/cell
        mov es:[di+2],bx                ; 3.61: cell 2 STRAIGHT from BX (BL
                                        ; = the c2 char, BH = ATTR_CONT) -
                                        ; the al reload goes, one less
                                        ; instruction per pair. The 3.32
                                        ; contract rides unchanged: the LEA
                                        ; below advances DI past both stores
                                        ; in ONE flagless instruction (the
                                        ; 3.29 PopAsk idiom) and the jnc
                                        ; @@feven after the loop is still
                                        ; shr cx,1's own parity bit - the
                                        ; odd tail char is painted whenever
                                        ; the width is odd (DEC/JNZ keep CF;
                                        ; the 8086 build was never wrong -
                                        ; LOOP keeps CF too). The PADN pad
                                        ; above recomputes from the offsets,
                                        ; so the loop head stays 4-aligned
        lea di,[di+4]
        dec cx                          ; fix 134: DEC/JNZ on -3 (LOOP is
        jnz @@p                         ; 11 cycles taken on a 386)
        else
        stosw
        mov al,bl
        stosw
        loop @@p
        endif
        jnc @@feven                     ; 3.23: odd width paints its last
        lodsb                           ; char (the 77th on 80 cols)
        stosw
@@feven:pop bx
        ret
@@pad:  mov ax,A_CONT or ' '            ; the whole row is padding
        mov cx,visCols
        rep stosw
        ret
WrCntRow endp

;------------------------------------------------------------------------------
; CachePos - remember curPos (start of current line) in the ring cache.
; A RING since fix 100: cHead is the next slot to write and a full
; cache overwrites its oldest entry - the old linear buffer shifted
; (CACHE_SZ-1)*4 bytes per call once full, and the GoLine/End walks
; call it once per line, so an 8088 paid more for the shift than for
; the scan itself. The most recent entry is always cHead-1; writes
; after ScrUp pops refill the popped slots top-down (LIFO), and the
; valid window is always [cHead-cCnt .. cHead-1]. cHead needs no
; reset anywhere: any position is right for an empty cache.
;------------------------------------------------------------------------------
CachePos proc
        mov bx,cHead
        shl bx,2                                ; *4
        if USE386
        mov eax,dword ptr curPos                ; 3.35: one dword through EAX
        mov dword ptr cache[bx],eax             ; (AX/DX pair -> EAX; runs once
        else                                    ; per line in the walks)
        GET32 curPos,ax,dx
        mov word ptr cache[bx],ax
        mov word ptr cache[bx+2],dx
        endif
        inc cHead
        and cHead,CACHE_MSK                     ; ring wrap (fix 100)
        .if (cCnt<CACHE_SZ)
                inc cCnt
        .endif
        ret
CachePos endp

;------------------------------------------------------------------------------
; GoLine - walk from BOF and position the reader on line CX:SI (the
; caller's count pair - 0 = BOF), rebuilding the cache and noting
; vPos/vTag for every line passed. 2.10 (fix 250): the walk count is
; the 32-bit CX:SI pair - one 16-bit DEC capped the End/Goto/scrollbar
; jump at 65.535 lines. SI rides as the high word because CachePos
; (AX/BX/DX only) and RdLine (uses list) both preserve it - the
; fix-101 register contract holds. 3.31 FIX: the body reloaded the
; count from curLine (GET32 curLine,cx,si) and silently ignored the
; caller's pair - fine for the eight callers whose count IS curLine,
; fatal for ScrDn's @@sdng (it passes frontier+1): the walk landed on
; the TOP and the below-line note seeded a false tag the next Downs
; re-consumed (see the 3.31 changelog). The four callers that relied
; on the curLine reload now load CX:SI explicitly.
;------------------------------------------------------------------------------
GoLine proc
        .if (cx == 0 && si == 0)        ; count 0: BOF (3.31: the caller's
                CLR32 curPos            ; pair decides, not curLine)
                mov cCnt,0
                call SeekSoft
                ret
        .endif
        if USE386
        ; 3.61 WARM START: the vPos ring holds up to 64 EXACT line starts
        ; - every writer pairs tag = the ABSOLUTE line with vPos = that
        ; line's start (LoadFirst, the cold paints, DrwUp1/DrwDn1, ScrUp's
        ; window notes, GoLine/WalkMax/CountFull/DoSearch), the same trust
        ; ScrUp/PgDn/DoSearch already put in ONE validated slot. Scan all
        ; 64 tags for the LARGEST one <= the target and walk from THERE:
        ; a jump landing inside a noted neighborhood (the scrollbar drag's
        ; next row, the PgDn/Up/DoSearch fallback re-anchors, a second
        ; Goto near the first) parses only the delta lines instead of the
        ; whole file from BOF - the drag's row change and the near-click
        ; drop from O(file) to O(delta). Line starts are STRICTLY
        ; monotonic in the line number (every line consumes its own EOL),
        ; so anchor <= target walks FORWARD only. When every tag sits
        ; above the target the BOF start below is byte-identical to the
        ; old behavior: the scan can only help, never hurt.
        push si,cx                      ; 3.61 CRITICAL FIX + the scan input:
        pop edx                         ; EDX = CX:SI as the TRUE 32-bit
                                        ; target - push SI (the high word)
                                        ; down FIRST, x86 pops the LAST
                                        ; push as the low word (the 3.09
                                        ; DrwBar idiom). 3.37's entry pushed
                                        ; CX first and loaded ESI = SI:CX -
                                        ; the pair SWAPPED - because the
                                        ; body was copied from WalkMax,
                                        ; whose OWN convention is CX high /
                                        ; SI low (the Goto handler documents
                                        ; it at the call site). GoLine's ten
                                        ; callers all pass CX LOW, SI HIGH
                                        ; (GET32 var,cx,si loads var+0 into
                                        ; CX; fix 250: "SI rides as the high
                                        ; word"), so every 386-build GoLine
                                        ; since 3.37 walked (low<<16|high)
                                        ; lines: for any target below 65536
                                        ; (high word 0) that is target*65536
                                        ; iterations - the walk always broke
                                        ; at EOF and LANDED THERE: the
                                        ; scrollbar click/drag, GotoBm, the
                                        ; PgDn/Up/DoSearch stale-tag
                                        ; re-anchors and End's shallow ring
                                        ; all jumped to EOF on the -3 build
                                        ; (the 8086 build was always right:
                                        ; its .while consumes CX:SI
                                        ; low-first, matching the callers).
                                        ; The 3.37 emulator battery missed
                                        ; it: its Goto runs through WalkMax
                                        ; (convention matches, no swap), its
                                        ; small files left eofSeen set (no
                                        ; @@sdng) with no slot aliasing (no
                                        ; @@upgo) and it has no mouse (no
                                        ; drag) - every GoLine path stayed
                                        ; dead on -3. The swap also poisoned
                                        ; the warm scan's compare input: EDX
                                        ; is the real target again, so the
                                        ; anchor search below finally sees
                                        ; what the caller asked for.
        xor edi,edi                     ; EDI = the best anchor; 0 = the BOF
                                        ; sentinel (line 0's start IS 0)
        xor ebp,ebp                     ; EBP = 1 once a tag > 0 made the
                                        ; anchor strictly better than BOF
        xor bx,bx
@@wsl:  mov eax,dword ptr vTag[bx]      ; the tag = the ABSOLUTE line
        cmp eax,edx
        ja @@wsn                        ; above the target: unusable
        cmp eax,edi
        jbe @@wsn                       ; not better than the best so far
        mov edi,eax
        mov ebp,1
@@wsn:  add bx,4
        cmp bx,VPOSN*4
        jb @@wsl
        test ebp,ebp
        jz @@wsb                        ; every tag sits above the target:
                                        ; the BOF start (EDI = 0 doubles as
                                        ; the walk counter's BOF value)
        mov bx,di
        and bx,VPOSN-1
        shl bx,2
        POS2CUR vPos,bx,ax      ; 3.64: the fold - the anchor's exact start
        jmp @@wsc
@@wsb:  mov dword ptr curPos,0          ; BOF (the old CLR32, unsplit)
@@wsc:  sub edx,edi                     ; THE WALK COUNT = target - anchor,
        push edx                        ; in LINES. SeekSoft clobbers DX
                                        ; (movzx edx,word ptr bLen + its DOS
                                        ; call), so the delta parks on the
                                        ; stack across it - the pop below
                                        ; feeds ESI on every path, BOF
                                        ; (delta = the whole target) included
        else
        ; 3.61 WARM START (8086): the same anchor scan - BX walks the 64
        ; slots, AX/DX carry the tag pair, CX:SI holds the target (CX
        ; low, SI high - the GET32 order) and DI:BP the best anchor
        ; (0:0 = the BOF sentinel, exact: line 0's start IS 0). Any tag
        ; <= the target that beats the best is kept; at the end DI:BP = 0
        ; means BOF, else curPos = the anchor's start and CX:SI = the
        ; delta. CX/SI survive the SeekSoft below (its 8086 body touches
        ; AX/DX/BX only), so the delta rides straight into the .while.
        xor di,di
        xor bp,bp
        xor bx,bx
@@wsl:  mov ax,word ptr vTag[bx]
        mov dx,word ptr vTag[bx+2]
        cmp dx,si                       ; the high words decide first
        ja @@wsn                        ; above the target: unusable
        jb @@wsi
        cmp ax,cx                       ; high equal: the low words decide
        ja @@wsn
@@wsi:  cmp dx,bp                       ; better than the best so far?
        jb @@wsn
        ja @@wst
        cmp ax,di
        jbe @@wsn
@@wst:  mov di,ax                       ; new best
        mov bp,dx
@@wsn:  add bx,4
        cmp bx,VPOSN*4
        jb @@wsl
        mov ax,di
        or ax,bp                        ; the pair test (3.57's one-form)
        jz @@wsb                        ; no anchor <= the target: BOF
        mov bx,di
        and bx,VPOSN-1
        shl bx,2
        POS2CUR vPos,bx,ax      ; 3.64: the fold - the anchor's exact
                                ; start (AX was the high scratch)
        sub cx,di                       ; the walk count = target - anchor
        sbb si,bp                       ; (anchor <= target: no borrow out)
        jmp @@wsc
@@wsb:  CLR32 curPos                    ; BOF: DI:BP = 0 = the counter
@@wsc:
        endif
        mov cCnt,0
        call SeekSoft                   ; anchors the reader at curPos (the
        mov cntMode,1                   ; consume-only walk: End and the
        if USE386
        ; 3.37: the walk counters ride EDI (the absolute line) and ESI
        ; (the remaining count). Their HIGH halves survive every callee
        ; (RdLine's uses pushes, CachePos, KeyAvail, SeekSoft's DOS call:
        ; all 16-bit ops), so inc/dec/cmp replace the pair adds, the
        ; limit is ONE dec test, the tag pair ONE dword store, and the
        ; CachePos call/ret round trip is fused away: ONE curPos load
        ; feeds the ring AND the vPos note. DI:BP is rebuilt at the
        ; single exit (the callers read the proven count as a pair).
        ; 3.61: EDI STARTS at the anchor (the absolute line, not 0) and
        ; ESI = the caller's target MINUS the anchor - the lines still to
        ; consume. The subtraction ran before SeekSoft (target - EDI, in
        ; LINES: curPos is a BYTE offset, never part of the count) and the
        ; stack kept the delta across the call.
        pop esi
        test esi,esi
        jz @@gld                        ; the target's start was already
                                        ; noted (anchor == target): parked
                                        ; with zero consumption, DI:BP =
                                        ; the target for the caller
@@gl:   mov eax,dword ptr curPos        ; the fused note (3.37)
        mov bx,cHead
        shl bx,2
        mov dword ptr cache[bx],eax     ; ring[cHead] (CachePos, inline)
        inc cHead
        and cHead,CACHE_MSK
        cmp cCnt,CACHE_SZ
        jae @F
        inc cCnt
@@:     mov bx,di
        and bx,VPOSN-1
        shl bx,2
        mov dword ptr vPos[bx],eax      ; vPos: line EDI's start
        mov dword ptr vTag[bx],edi      ; the tag = the exact line
        call RdLine                     ; (DI/BP ride RdLine's uses list)
        test al,al
        jz @@gld
        inc edi
        dec esi
        jnz @@gl
@@gld:  rol edi,16                      ; DI:BP back for the caller:
        mov bp,di                       ; BP = the high word, then swap
        rol edi,16                      ; back - DI = the low word
        else
        ; 3.61: DI:BP STARTS at the anchor (the absolute line, not 0) and
        ; CX:SI = the delta - the .while below consumes exactly the lines
        ; between them, the notes carry absolute numbers (3.19/3.20) and
        ; a delta of 0 passes the .while with zero consumption (DI:BP =
        ; the target the caller asked for).
        .while (cx || si)               ; scrollbar jump ~2x faster on
                call CachePos           ; big files (fix 76: the text is
                mov bx,di               ; 3.20 FIX: the slot index is DI
                and bx,VPOSN-1          ; mod 64 (DI:BP's LOW word; 3.19
                shl bx,2                ; indexed BP, the high word).
                VPSTORE bx              ; 3.19: vPos: line DI:BP's start
                mov word ptr vTag[bx],di   ; 3.20: the tag = the line
                mov word ptr vTag[bx+2],bp
                call RdLine             ; (DI/BP ride RdLine's uses list)
                .break .if (!al)        ; starts - the store scanner is
                add di,1                ; 3.19: the note counter advances
                adc bp,0                ; with the walk
                sub cx,1                ; twice the cost of this one).
                sbb si,0                ; CX AND SI survive both calls
                                        ; (101: RdLine saves its uses set
                                        ; and the ring CachePos never
                                        ; loads SI or DX - no string op)
        .endw
        endif
        mov cntMode,0
        ret
GoLine endp


;------------------------------------------------------------------------------
; WalkMax (3.00) - the on-demand walker for End and Goto: walk from BOF,
; counting lines, until EOF, ESC, or the CX:SI limit. The full-file
; pre-scan is gone, so "how many lines does this file have" is answered
; HERE, the moment a jump needs it - the reader pays only the bytes the
; jump really uses, and the progress bar runs live (FillBuf repaints it
; per 32 KiB block during the walk). Every line start rides
; CachePos's 64-entry ring: after the walk the start of line T-23 is
; still in the ring (only 22 entries were written after it, plus ONE
; junk entry - the failed read's own CachePos record - which sits at
; slot T mod 64, never at (T-23) mod 64), so the caller positions the
; view from the cache WITHOUT a second walk. Returns DI:BP = T (the
; number of lines proven to exist: lines 0..T-1), CF=1 when the CX:SI
; limit was reached (reader parked exactly on line T's start), CF=0 on
; EOF or ESC. On a REAL eof the trailing partial line is counted too
; (curPos beyond the last recorded start) and totLines/eofSeen are
; finalized; on an ESC abort (the KeyAvail peek faked the EOF,
; escHit says so) totLines only grows to the partial count and eofSeen
; stays clear - the next frontier read keeps discovering. CX and SI
; survive (CachePos touches AX/BX/DX, RdLine saves its uses set: the
; GoLine contract). The check runs BEFORE each CachePos, so a limit of
; 0 walks nothing and positions at BOF.
;------------------------------------------------------------------------------
WalkMax proc
        ; 3.01: the caller sets curPos before calling (BOF for Goto,
        ; fileSize-BACKSCAN for End's seek-near-end path).
        mov scanning,1                  ; 3.24: the gauge reads progress
        mov cCnt,0
        call SeekSoft
        mov cntMode,1
        mov escHit,0
        if USE386
        ; 3.37: the counters ride EDI/ESI like GoLine's (the high halves
        ; survive RdLine, CachePos, KeyAvail, EatEsc and SeekSoft's DOS
        ; call): the limit test is ONE cmp, the per-line count ONE inc,
        ; the tag pair ONE dword store, CachePos fused into the note.
        xor edi,edi
        push cx,si
        pop esi                         ; ESI = CX:SI (the limit)
        else
        xor di,di                       ; DI:BP = lines proven so far
        xor bp,bp
        endif
        ; 3.19: vPos notes are only valid with ABSOLUTE line numbers.
        ; Goto (and End's wrap path) start at BOF with DI:BP = the true
        ; line number; End's near-EOF tail walk numbers lines from the
        ; seek point - its notes would index vPos with WRONG line
        ; numbers, so it notes nothing (the End handler records the
        ; landing top and the line above from the ring instead).
        mov wNote,0
        .if (!word ptr curPos && !word ptr curPos+2)
                mov wNote,1             ; BOF start: DI:BP is absolute
        .endif
@@wl:   if USE386
        cmp edi,esi                     ; the limit reached? (one cmp)
        jae @@done
        else
        mov ax,di                       ; the limit reached?
        mov dx,bp
        sub ax,si
        sbb dx,cx
        jae @@done
        endif
        ; 3.12: throttle ESC to every 16 lines. KeyAvail costs a segment
        ; load + memory each call; long Goto/End walks paid it once per
        ; line. 16-line latency is still sub-frame. ESC is CONSUMED
        ; (EatEsc) so it does not leak into Main's poll.
        test di,0Fh
        jnz @@noesc
        KeyAvail
        jz @@noesc
        cmp ax,011Bh
        jne @@noesc
        EatEsc
        mov escHit,1
        jmp @@eof
@@noesc:
        if USE386
        mov eax,dword ptr curPos        ; the fused note (3.37): one load
        mov bx,cHead                    ; feeds the ring and the tag
        shl bx,2
        mov dword ptr cache[bx],eax     ; ring[cHead] (CachePos, inline)
        inc cHead
        and cHead,CACHE_MSK
        cmp cCnt,CACHE_SZ
        jae @F
        inc cCnt
@@:     .if (wNote)
                mov bx,di
                and bx,VPOSN-1
                shl bx,2
                mov dword ptr vPos[bx],eax  ; vPos: line EDI's start
                mov dword ptr vTag[bx],edi  ; the tag = the exact line
        .endif
        else
        call CachePos                   ; record the start of line T
        .if (wNote)
                mov bx,di               ; 3.20 FIX: (DI:BP) mod 64 = DI mod
                and bx,VPOSN-1          ; 64 (65536 = 1024*64): DI is the
                shl bx,2                ; LOW word - 3.19 indexed BP (the
                VPSTORE bx              ; high word, 0 below 64K lines)
                mov word ptr vTag[bx],di   ; 3.20: the tag = the line
                mov word ptr vTag[bx+2],bp
        .endif
        endif
        call RdLine
        test al,al
        jz @@eof
        if USE386
        inc edi
        else
        add di,1
        adc bp,0
        endif
        jmp @@wl
@@done: if USE386
        rol edi,16                      ; DI:BP back for the caller
        mov bp,di
        rol edi,16
        endif
        stc                             ; limit reached: line T exists as a
        jmp @@grow                      ; start (the reader is on it)
@@eof:  if USE386
        rol edi,16                      ; the ESC path lands here with
        mov bp,di                       ; EDI unconverted - DI:BP back
        rol edi,16                      ; (EDI itself is restored: two
        endif                           ; rols are an identity)
        mov cntMode,0
        mov wDest,offset lBuf
        .if (!escHit)                   ; a REAL eof: count the trailing
                cmp cCnt,0              ; partial line (the failed read's
                je @@npop               ; start is cache entry cHead-1;
                mov bx,cHead            ; nothing consumed = no partial;
                dec bx                  ; an EMPTY file recorded nothing)
                and bx,CACHE_MSK
                shl bx,2
                mov ax,word ptr cache[bx]
                mov dx,word ptr cache[bx+2]
                cmp dx,word ptr curPos+2
                ja @@npop
                jb @@pt
                cmp ax,word ptr curPos
                jae @@npop
@@pt:           if USE386
                inc edi
                else
                add di,1                ; the partial line exists: T++
                adc bp,0
                endif
                jmp @@edn
@@npop:         .if (cCnt)              ; 3.00: no partial - the failed
                dec cHead               ; read's own start (== curPos,
                and cHead,CACHE_MSK     ; the EOF marker) is still in
                dec cCnt                ; the ring: pop it, so cHead-1
                .endif                  ; is ALWAYS the last proven
                                        ; line's start when the walk
                                        ; ends on eof (the End/Goto
                                        ; cache reads count back from
                                        ; cHead with one fixed offset)
@@edn:  if USE386
        rol edi,16                      ; DI:BP back for the caller
        mov bp,di
        rol edi,16
        endif
        mov eofSeen,1           ; the total is final
        SET32 totLines,di,bp
        clc
        jmp @@wx
        .endif
@@grow: GET32 totLines,ax,dx             ; totLines = max(totLines, T):
                                         ; the walk proved T lines, never
        cmp dx,bp                       ; fewer than was already known
        ja @@tlk
        jb @@tls
        cmp ax,di
        jae @@tlk
@@tls:  SET32 totLines,di,bp
@@tlk:  cmp escHit,1                 ; 3.09: CF=1 when the limit was reached (escHit=0), CF=0 on an ESC abort - the old "clc" wiped the stc of @@done
@@wx:   mov scanning,0                  ; 3.24: the walk is over
        mov cntMode,0
        mov wDest,offset lBuf
        ret
WalkMax endp

;------------------------------------------------------------------------------
; CFEND - CountFull's line end (3.04): the two INLINE things a counted
; line costs - the 32-bit increment of DI:BP and the ring write of the
; NEXT line's start, which SI points at (block-relative). Expands
; CachePos's write without the call. Clobbers AX; preserves SI CX DI
; BP and - via the pair of pushes - BX DX, which the scan loops hold
; (BX = the block's end, DX = the re-scan's byte count).
;------------------------------------------------------------------------------
CFEND   macro
        LOCAL cfe1
        if USE386
        ; 3.36 FIX (the 3.35 End regression, "End salta a una linea mas
        ; alla del final" on -3 only): the 3.35 branch broke BOTH halves
        ; of the macro's contract. (1) It clobbered BX (mov bx,cHead)
        ; while the scan loops hold BX = the block's END live across
        ; every CFEND - the 8086 branch saves it with push/pop for
        ; exactly that reason. With BX holding slot(line) (0..252),
        ; "cmp si,bx / jae" at every CR fired the block-edge path
        ; spuriously: cfCR armed mid-block, the next @@refill's
        ; first-byte check counted a phantom line per block, and
        ; @@ceof's pending-CR test added one more at EOF - End landed
        ; past the last line. (2) It dropped the "- offset bBuf" of the
        ; next-start compute (SI is block-RELATIVE), so every ring
        ; entry the walk wrote sat bBuf bytes past the true line start.
        ; The fix keeps the push/pop BX pair (DX needs no save: the
        ; 32-bit math never leaves EAX) and does the whole next-start
        ; as one 32-bit expression: movzx reads SI only (ESI's high
        ; half is garbage in a 16-bit segment).
        add di,1                          ; T++ (ADD, not INC: the ADC below
        adc bp,0                          ; needs ADD's own carry)
        push bx
        movzx eax,si                      ; EAX = the scan pointer
        sub eax,offset bBuf               ; block-relative -> file offset
        add eax,dword ptr bBase           ; EAX = the next line's start
        mov bx,cHead
        shl bx,2
        mov dword ptr cache[bx],eax       ; ring[cHead] (CachePos inline)
        inc cHead
        and cHead,CACHE_MSK
        cmp cCnt,CACHE_SZ
        jae cfe1
        inc cCnt
cfe1:                                   ; 3.19: vPos: line DI:BP (the line
        mov bx,di                       ; whose start is EAX). 3.20 FIX:
        and bx,VPOSN-1                  ; the slot index is DI mod 64 - DI
        shl bx,2                        ; is the LOW word (BP the high);
        mov dword ptr vPos[bx],eax      ; 3.19's BP put every note in
        mov word ptr vTag[bx],di        ; slot 0 below 64K lines;
        mov word ptr vTag[bx+2],bp      ; 3.20: the tag = the exact line
        pop bx
        else
        add di,1                        ; T++ (32-bit, inline)
        adc bp,0
        push bx,dx
        mov ax,si
        sub ax,offset bBuf
        add ax,word ptr bBase           ; AX:DX = the next line's start
        mov dx,word ptr bBase+2
        adc dx,0
        mov bx,cHead
        shl bx,2
        mov word ptr cache[bx],ax       ; ring[cHead] = the next line's
        mov word ptr cache[bx+2],dx     ; start (CachePos, inline - 3.04)
        inc cHead
        and cHead,CACHE_MSK
        cmp cCnt,CACHE_SZ
        jae cfe1
        inc cCnt
cfe1:                                   ; 3.19: vPos: line DI:BP (the line
        mov bx,di                       ; whose start is AX:DX). 3.20 FIX:
        and bx,VPOSN-1                  ; the slot index is DI mod 64 - DI
        shl bx,2                        ; is the LOW word (BP the high);
        mov word ptr vPos[bx],ax        ; 3.19's BP put every note in
        mov word ptr vPos[bx+2],dx      ; slot 0 below 64K lines
        mov word ptr vTag[bx],di        ; 3.20: the tag = the exact line
        mov word ptr vTag[bx+2],bp
        pop dx,bx
        endif
        endm

;------------------------------------------------------------------------------
; CountFull (3.04) - End's unknown-total pass: ONE flat scan from the
; caller's curPos (BOF) to EOF that counts the line ends straight out
; of the buffer. Replaces WalkMax there: WalkMax paid, per line,
; RdLine's call with its 7-register save/restore, the CachePos call,
; the curPos update with the unget adjust and the length byte - ~200
; cycles on top of the scan, all for one number. Here a line end costs
; two INLINE things (CFEND): the DI:BP increment and the ring write of
; the next line's start - the ring stays exact (cache[cHead-23] is the
; start of line T-23), so End positions the last view with no second
; pass. A CRLF whose LF is EATEN (inc si) shifts the scan schedule one
; byte, so that path re-enters through @@dres/@@pres: the remaining
; dword/pair count is recomputed from SI (the byte tails' own counters
; would over-run BX by the eat - the fuzzing's third catch; RdLine
; never sees it because a CRLF there ENDS the line and exits). The scan rides the same FillBuf (the progress bar stays live,
; error-as-EOF is inherited); bBase advances per block like RdLine's
; @@refill and curPos = bBase is materialized at every refill, so the
; reader invariant holds at every exit. A CR in the last byte of a
; block crosses the boundary on the cfCR flag (no GetByte, no unget
; slot): the first byte of the next block decides CRLF (eat the LF) or
; CR-only (the byte opens the next line and is scanned normally). ESC
; aborts per 32 KiB block (a few ms of scan between polls) and is
; CONSUMED (EatEsc): totLines grows to the count (never shrinks) and
; eofSeen stays 0 - the same frontier contract as WalkMax's abort, and
; the ring's frontier entry is popped so cache[cHead-1] is the last
; COMPLETED line's start (T = 0 keeps the line-0 entry: it anchors the
; view read). On a REAL eof the trailing partial line counts too, a
; file that ends in a terminator leaves the ghost entry (== curPos)
; which is popped, an empty file's single entry pops the same way, and
; totLines/eofSeen are finalized. Semantics are RdLine's: CR/LF/CRLF
; (CRLF counts ONE), VT/FF are data, the final partial line counts, an
; empty file is 0 lines. Returns DI:BP = T (the line ends counted, the
; trailing partial line included) and CF=0 - there is no limit:
; CountFull always runs to EOF (Goto keeps WalkMax: it stops at a
; limit). Clobbers AX BX CX DX SI DI BP. The caller sets curPos before
; calling.
;------------------------------------------------------------------------------
CountFull proc
        mov scanning,1                  ; 3.24: the gauge reads progress
        mov cCnt,0
        mov stEvery,3                   ; 3.26: first block paints the
                                        ; status, then every 4th (128 KiB)
        ; hard re-anchor at curPos (NOT SeekSoft): the inside-block
        ; reuse leaves bLen>0 with the DOS pointer past the buffered
        ; block, and @@refill's bBase+=bLen would then skip the unread
        ; tail - End calls here with curPos=0 while block 0 is still
        ; buffered (the common first End). The same anchor SeekSoft's
        ; @@hard uses, one AH=42h per pass.
        mov bx,hFile
        mov ax,4200h
        mov cx,word ptr curPos+2
        mov dx,word ptr curPos
        int 21h
        CPY32 bBase,curPos
        mov bLen,0
        mov bIdx,0
        ; 3.07: DI:BP starts at cfLines (the count PROVEN at the saved
        ; frontier) when cfValid, so a resumed pass keeps an ABSOLUTE running
        ; total - the scan from curPos=cfPos adds the lines it finds on top of
        ; cfLines, and totLines is correct at EOF without recounting
        ; 0..cfPos. cfValid=0 (fresh file or EOF reached) starts at 0 as
        ; before. curPos already = cfPos (the caller set it), so the ring
        ; entry below records cfPos as the start of the next line - the right
        ; byte offset for the ring, regardless of cfLines' magnitude.
        .if (cfValid)
                GET32 cfLines,di,bp
        .else
                xor di,di                   ; DI:BP = 0 (BOF scan)
                xor bp,bp
        .endif
        mov cfCR,0                      ; no CR pending at entry
        mov bx,cHead                    ; record line 0's start (inline
        shl bx,2                        ; CachePos): even an empty file
        GET32 curPos,ax,dx               ; records it - the entry becomes
                                         ; the EOF ghost the pop below
        mov word ptr cache[bx],ax       ; removes, exactly like
        mov word ptr cache[bx+2],dx     ; WalkMax's failed-read record
        inc cHead
        and cHead,CACHE_MSK
        cmp cCnt,CACHE_SZ
        jae @@cf0
        inc cCnt
@@cf0:  mov bx,di                       ; 3.19: vPos: the first scanned
        and bx,VPOSN-1                  ; line's start (DI:BP = cfLines
        shl bx,2                        ; or 0 - absolute either way;
        mov word ptr vPos[bx],ax        ; AX/DX still hold curPos). 3.20
        mov word ptr vPos[bx+2],dx      ; FIX: index DI (the LOW word) +
        mov word ptr vTag[bx],di        ; the exact-line tag
        mov word ptr vTag[bx+2],bp
        ; --- refill: bBase advances by the consumed block (the DOS
        ; pointer is at bBase+bLen, fix 42) and curPos = bBase is
        ; materialized for ShowProg and for the exits (fix 37) ---
@@refill:
        mov ax,bLen
        add word ptr bBase,ax
        adc word ptr bBase+2,0
        CPY32 curPos,bBase
        ; 3.12: mirror DI:BP into curLine so DrwSt paints "Line N/?".
        SET32 curLine,di,bp
        ; 3.26: the status repaint runs every 4th block (128 KiB) now -
        ; the text build plus the full-row pad once per 32 KiB was 4x
        ; the visual need: the line number jumps ~1400 lines per block
        ; on this source file anyway. The GAUGE still moves every block:
        ; FillBuf calls ShowProg after each refill (a DIV + one compare
        ; when the filled count is unchanged). stEvery starts at 3 so
        ; the FIRST block paints, then every 4th.
        inc stEvery
        cmp stEvery,4
        jb @@nostat
        mov stEvery,0
        call DrwSt
@@nostat:
        call FillBuf
        test ax,ax
        jz @@ceof
        mov si,offset bBuf
        .if (cfCR)                      ; the CR that ended the last
                mov cfCR,0              ; block: the first byte of this
                mov al,[si]             ; one decides CRLF (eat the LF)
                cmp al,10               ; or CR-only (this byte opens the
                je @@crlf2              ; next line) - no GetByte, no
                CFEND                   ; unget slot; the CR-only byte
                jmp @@cresd             ; is scanned normally below
@@crlf2:        inc si
                CFEND
@@cresd:
        .endif
        KeyAvail                        ; 3.05: ANY key aborts per BLOCK -
        jz @@cnoesc                     ; one poll per 32 KiB, a few ms
        ; of scan between polls. Unlike 3.04 (ESC-only, ESC consumed)
        ; any key aborts and is LEFT in the BIOS ring: the End handler
        ; finishes positioning the view at the frontier (T - LINES_VIS)
        ; and returns to Main's @@poll, which re-reads the SAME key and
        ; routes it - so pressing Up while counting aborts AND moves up
        ; one line (the "last counted line - 1" the user wants), with a
        ; single keystroke. No EatEsc here: the key is the user's next
        ; command, not a throwaway signal.
        jmp @@cabort
@@cnoesc:
        mov bx,bLen
        add bx,offset bBuf              ; BX = the block's end
        if USE386
        ; --- SWAR dword loop: hasless(v,10h) candidate filter.
        ; FIX: the 3.04 form `and eax,0F0F0F0Fh; lea edx,[eax-01010101h];
        ; not eax; and eax,edx; test eax,80808080h` keeps the LOW nibble
        ; of each byte and then applies haszero - so a byte is flagged iff
        ; its LOW nibble is zero (byte in {00,10,20,...,F0}), NOT iff the
        ; byte < 10h as the comment claimed. CR (0Dh) and LF (0Ah) have low
        ; nibbles D and A, so they are NEVER flagged by 3.04's fast path;
        ; a CR/LF is counted only when another byte in the SAME dword has a
        ; zero low nibble (space, NUL, 0, @, P, `, p, or any 0xN0). That
        ; under-counts on prose/data and matches the symptom of the "15 s
        ; End" on text files with few such bytes (the 8086 pair path, used
        ; when USE386 is false, does NOT have this bug - it scans every
        ; byte via the sub al,10 / cmp al,3 window).
        ;
        ; The fix uses the standard hasless(x,n) = (x - 0101..1n) & ~x,
        ; tested on bit 7: a byte is < 10h iff (byte - 10h) borrows out of
        ; bit 7, i.e. (byte < 10h) <=> bit7 of (v-0x10101010)&~v is set.
        ; This flags EXACTLY {00..0F} (CR, LF, NUL, BEL, TAB, VT, FF all
        ; included) - the same set the comment intended - with one fewer
        ; ALU op than 3.04: no separate AND mask and no standalone NOT,
        ; because the subtract carries the threshold and NOT edx folds ~v.
        ; The re-scan (lines @@db..@@dwn) is UNCHANGED: it already classifies
        ; every byte < 10h correctly (CR/LF end a line, NUL/VT/FF are data),
        ; so widening the candidate set to exactly {00..0F} adds only the
        ; dwords that 3.04 was silently missing. Correctness: verified in
        ; Python against 2M random dwords (hasless == "any byte < 0x10",
        ; 0 mismatches) and end-to-end against the reference line count on
        ; buffers ranging from space_frac=0 (pure prose) to 0.30 (code).
        ; Speed: same 18 cycles/dword as 3.04's taken path (both are 6
        ; ALU+1 lodsd+1 jz), 21 vs 26 code bytes (5 fewer fetch bytes per
        ; dword helps a fetch-bound 386). The candidate set is wider, so the
        ; re-scan runs a touch more often (~1 dword in 12 on 50-byte lines),
        ; ~5 % slower on the hot path BUT it now counts every CR/LF -
        ; 3.04 was burning the time AND undercounting.
        mov ax,bx
        sub ax,si                       ; bytes left in the block
        shr ax,2                        ; AX = full dwords (ZF = none)
        jz @@ctail
        mov cx,ax
@@dw:   lodsd                           ; EAX = the dword, SI += 4
        mov edx,eax                     ; preserve v for ~v
        sub eax,10101010h               ; per-byte subtract of the threshold
                                        ; 10h: a byte < 10h borrows out of
                                        ; bit 7
        not edx                         ; ~v
        and eax,edx                     ; (v - 0x10101010) & ~v
        test eax,80808080h              ; bit7 set per byte < 10h
        jz @@dwn
        sub si,4                        ; candidate: re-scan it exactly
        mov dx,4
@@db:   mov al,[si]
        inc si
        cmp al,13
        je @@dcr
        cmp al,10
        je @@dlf
@@dbn:  dec dx
        jnz @@db
@@dwn:  dec cx                          ; fix 134: DEC/JNZ, not LOOP
        jnz @@dw
        jmp @@ctail
@@dcr:  cmp si,bx                       ; CR: block edge?
        jae @@dpcr
        cmp byte ptr [si],10
        je @@dcrlf
        CFEND                           ; CR only: SI is right
        jmp @@dbn
@@dcrlf: inc si                         ; CRLF: eat the LF - it shifts the
        CFEND                           ; dword schedule one byte: the
        jmp @@dres                      ; count is recomputed from SI
@@dpcr: mov cfCR,1                      ; the CR ends the block: the next
        dec dx                          ; block's first byte decides
        jnz @@db
        jmp @@dwn
@@dlf:  CFEND                           ; LF: consumed, SI is right
        jmp @@dbn
@@dres: mov ax,bx                       ; the re-scan's eat moved SI off
        sub ax,si                       ; the dword schedule: recompute
        shr ax,2                        ; the full-dword count (ZF = none)
        jz @@ctail                      ; and re-enter - every byte up to
        mov cx,ax                       ; BX is scanned exactly once
        jmp @@dw
@@ctail:
        mov ax,bx
        sub ax,si                       ; 0..3 bytes: byte tail (the
        jz @@refill                     ; @@dres recomputes keep it there)
        mov cx,ax
@@ctb:  mov al,[si]
        inc si
        cmp al,13
        je @@ctcr
        cmp al,10
        je @@ctlf
@@ctn:  dec cx                          ; fix 134: DEC/JNZ on -3
        jnz @@ctb
        jmp @@refill
@@ctlf: CFEND
        jmp @@ctn
@@ctcr: cmp si,bx                       ; CR: block edge?
        jae @@ctpc
        cmp byte ptr [si],10
        je @@ctl2
        CFEND                           ; CR only
        jmp @@ctn
@@ctl2: inc si                          ; CRLF: eat the LF - it shifts the
        CFEND                           ; schedule one byte: recompute and
        jmp @@dres                      ; re-enter (the tail's own counter
                                        ; would over-run BX by the eat)
@@ctpc: mov cfCR,1                      ; the CR ends the block
        jmp @@refill
        else
        ; --- pair loop (8086): two bytes per MOV, the same sub/cmp
        ; window as RdLine's consume scanner ((b-10) <= 3 = candidate;
        ; 10 = LF, 13 = CR, 11/12 VT/FF are plain data) ---
        mov ax,bx
        sub ax,si                       ; bytes left in the block
        shr ax,1                        ; AX = pairs (ZF = none)
        jz @@ctail
        mov cx,ax
@@pw:   mov ax,[si]
        ADD2 si
        sub al,10
        cmp al,3
        jbe @@plo
        sub ah,10
        cmp ah,3
        jbe @@phi
@@pwn:  loop @@pw                       ; LOOP on the 8086 (fix 134: 17
        jmp @@ctail                     ; taken beats dec+jnz's 19)
@@plo:  cmp al,3
        je @@pcf1                       ; CR at P1
        test al,al
        jnz @@p1d                       ; LF at P1: the next line starts
        dec si                          ; at P2 (SI steps back onto it -
        CFEND                           ; the pair was consumed whole)
        jmp @@pwn
@@p1d:  sub ah,10                       ; VT/FF at P1: data - P2 decides
        cmp ah,3
        jbe @@phi
        jmp @@pwn
@@pcf1: cmp ah,10                       ; CR at P1: P2 = the LF of a CRLF
        je @@plf1                       ; (SI right) or the next line's
        dec si                          ; first byte (SI steps back onto
        CFEND                           ; it - fix 141's contract; the
        jmp @@pwn                       ; borrowed byte rejoins the scan
@@plf1: CFEND                           ; SI is right: the line ended,
        jmp @@pwn                       ; the next one starts at SI
@@phi:  cmp ah,3
        je @@pcf2                       ; CR at P2: peek the next byte
        test ah,ah
        jz @@plf1                       ; LF at P2: consumed with the pair
        jmp @@pwn                       ; VT/FF: both were data
@@pcf2: cmp si,bx                       ; P2 CR: block edge?
        jae @@ppcr
        cmp byte ptr [si],10
        je @@pl3
        CFEND                           ; CR only: SI right
        jmp @@pwn
@@pl3:  inc si                          ; CRLF: eat the LF - it shifts the
        CFEND                           ; pair schedule one byte: the
        jmp @@pres                      ; count is recomputed from SI
@@ppcr: mov cfCR,1                      ; the CR ends the block: the next
        jmp @@pwn                       ; block's first byte decides
@@pres: mov ax,bx                       ; the eat moved SI off the pair
        sub ax,si                       ; schedule: recompute the pair
        shr ax,1                        ; count (ZF = none) and re-enter
        jz @@ctail                      ; - every byte up to BX is scanned
        mov cx,ax                       ; exactly once
        jmp @@pw
@@ctail:
        mov ax,bx
        sub ax,si                       ; 0..1 bytes: byte tail
        jz @@refill
        mov cx,ax
@@ctb:  mov al,[si]
        inc si
        cmp al,13
        je @@ctcr
        cmp al,10
        je @@ctlf
@@ctn:  loop @@ctb                      ; VT/FF: plain data
        jmp @@refill
@@ctlf: CFEND
        jmp @@ctn
@@ctcr: cmp si,bx                       ; CR: block edge?
        jae @@ctpc
        cmp byte ptr [si],10
        je @@ctl2
        CFEND                           ; CR only
        jmp @@ctn
@@ctl2: inc si                          ; CRLF: eat the LF - it shifts the
        CFEND                           ; schedule one byte: recompute and
        jmp @@pres                      ; re-enter (the tail's own counter
                                        ; would over-run BX by the eat)
@@ctpc: mov cfCR,1                      ; the CR ends the block
        jmp @@refill
        endif
@@ceof: ; EOF (or error-as-EOF, 112): curPos = bBase (materialized
        ; above). A pending CR is a line end whose next line would
        ; start at EOF: count it - the entry it writes IS the ghost
        ; the pop below removes (a final CR counts once, not twice:
        ; the fuzzing's first catch).
        .if (cfCR)
                mov cfCR,0
                add di,1
                adc bp,0
                call CachePos                            ; AX/BX/DX free here; DI:BP, SI and CX intact (276)
        .endif
        ; a REAL eof: the trailing partial line (the bytes after the
        ; last terminator) counts; a file that ends in a terminator
        ; leaves the ghost entry (== curPos) - pop it, so cache[cHead-1]
        ; is ALWAYS the last proven line's start when the pass ends on
        ; eof (the End cache reads count back from cHead with one fixed
        ; offset)
        cmp cCnt,0
        je @@cnpop
        mov bx,cHead
        dec bx
        and bx,CACHE_MSK
        shl bx,2
        mov ax,word ptr cache[bx]
        mov dx,word ptr cache[bx+2]
        cmp dx,word ptr curPos+2
        ja @@cnpop
        jb @@cpt
        cmp ax,word ptr curPos
        jae @@cnpop
@@cpt:  add di,1                ; the partial line exists: T++
        adc bp,0
        jmp @@cfin
@@cnpop:
        .if (cCnt)              ; the ghost (the last entry, == curPos,
                dec cHead       ; the EOF marker) is popped - cCnt is
                and cHead,CACHE_MSK ; always >= 1 here (line 0's entry),
                dec cCnt        ; so the ring never empties on this path
        .endif
@@cfin: mov eofSeen,1           ; the total is final
        SET32 totLines,di,bp
        ; 3.07: the count reached EOF - the total is final, there is no
        ; frontier to save (the next End takes the KNOWN branch, no
        ; CountFull). Clear the saved frontier so a later truncation or
        ; re-open does not resume from a stale offset.
        mov cfValid,0
        mov scanning,0                  ; 3.24
        clc
        ret
@@cabort:
        ; materialize curPos = bBase + (SI - bBuf): the scan's exact
        ; stop - the frontier, the start of line T. The pending CR,
        ; if any, was resolved before the poll, so the ring's last
        ; entry and curPos agree.
        mov ax,si
        sub ax,offset bBuf
        add ax,word ptr bBase
        mov dx,word ptr bBase+2
        adc dx,0
        SET32 curPos,ax,dx
        test di,di                ; pop the frontier entry: the ring holds
        jnz @@cabp              ; the COMPLETED lines' starts only, like
        test bp,bp                ; WalkMax's abort (the next line's start
        jz @@cabn               ; rides curPos). T = 0 keeps the line-0
@@cabp: .if (cCnt)              ; entry: it anchors the .else view read
                dec cHead       ; in Main
                and cHead,CACHE_MSK
                dec cCnt
        .endif
@@cabn: GET32 totLines,ax,dx             ; totLines = max(totLines, T): the
                                         ; scan proved T lines, never fewer
        cmp dx,bp                   ; than was already known
        ja @@ctlk
        jb @@ctls
        cmp ax,di
        jae @@ctlk
@@ctls: SET32 totLines,di,bp
@@ctlk: ; 3.07: save the count frontier so the next End RESUMES here
        ; instead of rescanning from BOF. curPos = the frontier byte
        ; offset (materialized above), DI:BP = T (the count PROVEN up to
        ; curPos). Only save a NON-trivial frontier: T = 0 means nothing
        ; was proven (empty file or abort on block 0) - resuming from 0
        ; is the same as scanning from BOF, so leave cfValid clear and
        ; let the next End scan from BOF (cheaper than a 1-line resume).
        ; The guard also skips curPos == fileSize (abort at EOF, which
        ; @@cfin should have caught, but defensively).
        test di,di
        jnz @@cfsave
        test bp,bp
        jz @@cnofr
@@cfsave:
        GET32 curPos,ax,dx
        cmp dx,word ptr fileSize+2
        jb @@cfput
        ja @@cnofr
        cmp ax,word ptr fileSize
        jae @@cnofr                  ; at/past EOF: nothing left to resume
@@cfput:
        SET32 cfPos,ax,dx
        SET32 cfLines,di,bp
        mov cfValid,1
@@cnofr:
        mov scanning,0                  ; 3.24
        clc                     ; eofSeen stays 0: the frontier keeps
        ret                     ; discovering (tailEnd stays clear)
CountFull endp
;------------------------------------------------------------------------------
; Buffered input engine (fixes 6, 7 and 42)
;------------------------------------------------------------------------------
; FillBuf - refill bBuf from the file (INT 21h AH=3Fh, BUFSZ bytes) and
; set bLen/bIdx. In STDIN mode hFile is 0 and handle 0 IS the pipe, so
; the same call buffers the stream (fix 75). NEW in 1.05: no AH=42h seek any more - the DOS file
; pointer equals bBase at every entry (open: 0; Seek moves the pointer
; AND sets bBase=curPos; FillBuf itself advances bBase by the bLen bytes
; just read), so the seek was one wasted DOS call per block (fix 42).
; Returns AX = the bytes read, 0 = EOF: RdLine's @@refill tests it
; right after the call (fix 106 - 1.15 returned progSize instead and
; the load hung). 3.04: NO register is preserved any more - the proc
; itself already clobbers BX (hFile), CX (BUFSZ/the count) and DX
; (bBuf), so the uses bx/cx/dx only rescued what the body destroyed;
; every caller now re-derives what it holds across the call (RdLine
; reloads SI and zeroes the exit reason at @@rfin, its @@slowin counts
; with DI against the slot end, GetByte reloads BX, HexDraw and
; DetectBinary count with DI against their buffer ends). Six bytes and
; eight cycles less per block; the dead count-parking pair fell with
; them (mov cx,ax / @@rst: mov ax,cx - parked for a reload that no
; path ever reached).
; 3.01: the walkMode ESC-peek was REMOVED from FillBuf and moved to
; WalkMax's loop. FillBuf's keyboard ring peek during the DOS read
; caused a false EOF at the first 32 KiB boundary (End stopped at
; line ~677). FillBuf now does a clean INT 21h AH=3Fh + ShowProg,
; nothing else.
FillBuf proc
        mov bx,hFile
        mov ah,3Fh
        mov dx,offset bBuf
        mov cx,BUFSZ
        int 21h
        jnc @@ok                        ; CF=1: AX is an error code, not
        xor ax,ax                       ; a byte count: treat it as EOF (112)
@@ok:   mov bLen,ax
        mov bIdx,0
        ; 3.27: the read frontier = bBase+bLen. Keep the HIGH-WATER
        ; mark in rdHi (the load progress the gauge shows when idle):
        ; a backward SeekSoft must not rewind it, and the read that
        ; hits EOF lands it exactly on fileSize. AX (bLen) and DX are
        ; PRESERVED: FillBuf's contract is AX=bLen and CountFull's
        ; loop tests it for EOF (an earlier draft clobbered AX and
        ; the walk never saw EOF - an infinite refill loop).
        push ax,dx
        if USE386
        mov eax,dword ptr bBase         ; 3.37: the high-water test as ONE
        movzx edx,word ptr bLen         ; dword compare (rdHi = bBase+bLen,
        add eax,edx                     ; one add + one cmp vs the pair's
        cmp eax,dword ptr rdHi          ; two-part unsigned dance); AX/DX
        jbe @@rdn                       ; still survive via the pushes
        mov dword ptr rdHi,eax
        else
        mov ax,word ptr bBase
        add ax,bLen
        mov dx,word ptr bBase+2
        adc dx,0
        cmp dx,word ptr rdHi+2
        ja @@rdh
        jb @@rdn
        cmp ax,word ptr rdHi
        jbe @@rdn
@@rdh:  mov word ptr rdHi,ax
        mov word ptr rdHi+2,dx
        endif
@@rdn:  pop dx,ax
        call ShowProg                   ; 3.00: the bar IS the position
        ret                             ; gauge - every refill repaints it
FillBuf endp                            ; (fileSize=0: STDIN, no bar)

; GetByte - AL = next byte, CF=1 on EOF. Consumed bytes advance bIdx;
; curPos is NOT updated here any more: curPos = bBase+bIdx is kept as an
; invariant and materialized by the callers (RdLine, fix 37).
; FIX 75: STDIN runs through the same 12 KiB engine as files (118) - hFile is
; 0 in pipe mode and handle 0 IS the pipe, so FillBuf's AH=3Fh works
; unchanged. 1.00 did one DOS call per byte here (a 385 KB pipe paid
; 385.063 calls, the exact problem fix 6 fixed for files); now it pays
; 32 (BUFSZ 12 KiB since 3.23), and RdLine's LODSW scanners serve pipes
; at full speed too.
GetByte proc
        .if (hFull)
                mov al,hByte
                mov hFull,0
                clc
                ret
        .endif
        mov bx,bIdx
        cmp bx,bLen                     ; fix 129: UNSIGNED. fix 118 had
        jb @@gb                         ; doubled BUFSZ to 8000h, where a
        mov ax,bLen                     ; FULL block's bLen reads -32768 in
        add word ptr bBase,ax           ; ASMC's SIGNED .if: every mid-block
        adc word ptr bBase+2,0          ; peek of the unget path "refilled"
        call FillBuf                    ; a whole block early and skipped it
        .if (!bLen)                     ; (a CR in the last byte of a full
                stc                     ; block loaded as garbage). 3.23
                ret                     ; shrank BUFSZ to 12288 - the signed
        .endif                          ; trap is gone - and jb/jae is what
        xor bx,bx                       ; fix 93 taught everywhere else.
@@gb:   mov al,byte ptr bBuf[bx]
        inc bIdx
        clc
        ret
GetByte endp

;------------------------------------------------------------------------------
; RdLine - read one line into lBuf (ASCIZ, up to LBUFCAP chars, fix 47)
; Returns AL=1 line read, AL=0 EOF. ES is saved and restored around the
; call (fix 60): the fast path runs with ES=DS so the data halves store
; through STOSB. bIdx is synced once per line (and before every escape
; to the slow path), so curPos = bBase+bIdx and FillBuf stay exact.
; The STORE scanner (display, fix 60) works in rounds of min(bytes
; left, capacity left) chars; its pair loop eats two bytes per LODSW:
;
;     LODSW / CMP AL,13 / CMP AL,10 / STOSB / MOV AL,AH /
;     CMP AL,13 / CMP AL,10 / STOSB / LOOP
;
; ~44.5 cycles per byte on an 8086 (1.07: ~61). VT/FF are plain data
; here (stored as characters), so the halves test CR/LF directly with
; two CMPs - cheaper than the 1.07 SUB window, which would force an
; extra restore before every STOSB.
;
; CONSUME scanner (fix 49+54+59): with cntMode set (CountLines), the
; line is not stored at all. The scanner eats FOUR bytes per iteration
; - both CR and LF fall in the unsigned window (b-10)<=3, so each half
; of each LODSW needs one SUB+CMP; hits are re-checked exactly (10=LF,
; 13=CR, 11/12 VT/FF are plain data). The two LODSW of an iteration
; leave SI past the pair and AL/AH exactly in the P1/P2 handler
; contract, so all four halves share @@candlo/@@candhi:
;   P1/P3 LF     : dec si (the partner opens the next line), dx=1
;   P1/P3 CR+LF  : si already right, dx=1
;   P1/P3 CR else: dec si, dx=1
;   P2/P4 LF/CR  : si already right; a CR peeks via GetByte (block
;                  edge and EOF included) and ungets a non-LF inline
;   VT/FF halves : plain data, the pair is consumed
; Tail bytes of a round (0..3, more only after VT-heavy rounds):
; single-byte checks with the same exits. ~24.25 cycles per byte (1.07:
; ~28.5, 1.05: ~62); CountLines reads the WHOLE file through here, so
; the load pass inherits the gain, and the >LBUFCAP tails of display
; lines run through the same scanner. The load pass costs one DOS read
; per 12 KiB block (FillBuf) plus this scan; BUFSZ is 12 KiB since 3.23
; (fix 118 had doubled it to 32 KiB - 3.23 gave 4 KiB back to svScr) and
; lives in RAM since fix 115, so the block costs no COM bytes
; (32 reads per 385 KB; fix 41's 16 KiB growth worry is ancient).
;------------------------------------------------------------------------------
RdLine proc uses bx cx dx si di bp
        push es,ds
        pop es                          ; ES = DS: the store loop uses
        mov di,wDest                    ; STOSB (fixes 60/63); the caller's
                                        ; ES is restored at the single exit
                                        ; (wDest = lBuf unless DrwCnt aims
                                        ; a view-cache slot at it, fix 63).
                                        ; NO entry NUL (fix 158): the single
                                        ; exit's @@dones always writes it
                                        ; before @@ret0. 3.42: the entry
                                        ; capacity load (mov cx,LBUFCAP /
                                        ; wrapOn -> visCols) is GONE - CX
                                        ; was never READ before its first
                                        ; rewrite: the caps ride SI at
                                        ; @@slowin (the 2.02f fix-226 wrap
                                        ; cap, 3.23 width) and the recomputed
                                        ; CX at @@sloop - 14 code bytes of
                                        ; dead stores on both builds
        xor dx,dx                       ; exit reason: 0 = EOF, 1 = EOL
        cmp hFull,0
        jne @@slowin                    ; a byte waits in the unget slot

        ; --- fast path: straight from bBuf (fix 41) ---
        xor bp,bp                       ; 0: storing, 1: consume-only
        .if (cntMode && !wrapOn)        ; 2.02: wrap uses the store scanner
                mov bp,1                ; even in count mode (capacity = visCols)
        .endif
        mov si,offset bBuf
        add si,bIdx
@@fx:   mov bx,bLen                     ; the fresh-block recompute of the
        add bx,offset bBuf              ; refill lives here too (fix 121:
        mov ax,bx                       ; FillBuf left bIdx=0, so @@rfin
        sub ax,si                       ; reloads SI and jumps here)
        test bp,bp                        ; AX = bytes left: @@full's entry
        jnz @@full                      ; contract (fix 84: 1.11 jumped
                                        ; there with the CALLER'S AX -
                                        ; CountLines got away with the
                                        ; curPos high word, but GoLine
                                        ; passes curPos low: at a
                                        ; block-straddling line the scan
                                        ; marched past BX through the whole
                                        ; segment, up to a 64 KiB runaway
                                        ; on the 386 - the scroll-down
                                        ; hang; the 8086 walked wrong
                                        ; since fix 76 too)

; --- store scanner (fix 60): two bytes per LODSW, STOSB with ES=DS ---
; A round covers min(bytes left, capacity left) chars. The pair loop
; eats two per iteration (~44.5 cycles/byte: 89 per pair) and every
; exit lands SI on the next line's first byte, so the shared
; @@donef/@@dones exits still sync bIdx only once per line. CR is
; tested first (DOS files end CRLF); the CR-only and CRLF cases reuse
; the partner byte already loaded in AH / at [SI-1], and a CR at the
; block edge goes through the shared @@crhi GetByte peek.
@@sloop: mov ax,bx
        sub ax,si                       ; bytes left in the block
        jz @@refill                     ; block consumed: refill
        mov cx,wDest
        .if (wrapOn)                   ; 2.02: wrap caps at the real width
                add cx,visCols         ; 3.23: was LINEWID
        .else
                add cx,LBUFCAP          ; target end: lBuf or a vCache
        .endif
        sub cx,di                       ; slot (fix 63): capacity left
        jz @@sful                       ; full line: consume the rest
        cmp ax,cx
        jbe @@sn
        mov ax,cx
@@sn:   if USE386
        cmp ax,4
        jb @@swr                        ; 1-3 bytes: the pairs path below
        shr ax,2                        ; AX = dwords of this round (fix
        mov cx,ax                       ; 80: a dword without CR/LF stores
        PADSW label byte                ; 3.00 (267): NOP pad to 4 (the
        PADN = (offset PADSW - offset ORGSTART) AND 3
        PADN = (4 - PADN) AND 3         ; 3.42: the inner "if USE386" that
        db PADN dup(90h)                ; repeated the outer gate is gone)
@@sw:   mov eax,[si]                    ; fix 160: MOV+ADD instead of LODSD
        add si,4                        ; (~12 vs 4+2 on a 386). fix 142:
        mov ebp,eax                     ; the dword stays in EBP - BP's
        mov edx,eax                     ; flag is read only at the @@fx
        xor eax,0A0A0A0Ah               ; entry - this is the parse that
        xor edx,0D0D0D0Dh               ; PgDn/PgUp and the no-cache
        and eax,edx                     ; repaints pay 23 times per page.
        lea edx,[eax-01010101h]         ; fix 133: EDX = cand-1 while EAX
        not eax                         ; KEEPS cand - the NOT eats the copy
        and eax,edx                     ; move, so (cand-1)&~cand costs 3
        test eax,80808080h             ; ops, not 4 (TEST doubles as the
        jnz @@swh                       ; mask: EAX is dead past the branch
        mov [di],ebp                    ; before @@dones). fix 160: the dword
        add di,4                        ; stores STRAIGHT from EBP - one
                                        ; STOSD was ~11 plus the fix 142 EAX
                                        ; feed, the MOV form writes the same
                                        ; 4 bytes in 4+2 (ES=DS: the same
                                        ; memory). The 0-3 residue bytes
                                        ; re-round through
@@swn:  dec cx                          ; @@sloop, which enters @@swr:
        jnz @@sw                        ; fix 134: DEC/JNZ, not LOOP - LOOP
        xor bp,bp                       ; fix 155: the store flag back to 0
        jmp @@sloop                     ; once per round - fix 142 parks the
                                        ; dword in EBP and a refill re-enters
                                        ; @@fx (121), whose "or bp,bp" must
                                        ; not test the dword or the rest of
                                        ; the line switches to consume mode
                                        ; and truncates at the block edge.
@@swh:  sub si,4                        ; candidate: re-scan it exactly.
                                        ; NO "sub di,4": the dword was
                                        ; never stored, DI already points
                                        ; at its store position - the 1.11
                                        ; copy-paste from the count scan's
                                        ; @@swh stored every candidate one
                                        ; dword early (fix 83): the line
                                        ; shifted 4 chars per TAB/08-0Fh
                                        ; dword, the writes could run
                                        ; below the slot start (into fName
                                        ; and the previous slot's length
                                        ; byte) and [wDest+255] wrapped
        mov dx,4
@@sr:   mov al,[si]                     ; fix 160: 4+2 vs LODSB ~12
        inc si
        cmp al,13
        je @@stc                        ; CR: shared peek exit
        cmp al,10
        je @@lfx                        ; LF: shared exit (canonical, 136)
        mov [di],al                     ; fix 160: 4+2 vs STOSB ~11 (ES=DS)
        inc di
        dec dx
        jnz @@sr
        jmp @@swn                       ; dword done: count it with CX
@@swr:
        endif
        shr ax,1                        ; AX = words of this round
        mov cx,ax
        jcxz @@st                       ; one odd byte: tail check
@@sp:   mov ax,[si]                     ; fix 161: 10+4 = 14 on an 8086 vs
        ADD2 si                        ; LODSW 16 (6 vs ~12 on -3);
                                        ; P1 = AL, P2 = AH
        cmp al,13
        je @@c1
        cmp al,10
        je @@l1
        stosb                           ; P1 is data
        mov al,ah
        cmp al,13
        je @@c2
        cmp al,10
        je @@l2
        stosb                           ; P2 is data
        loop @@sp
        jmp @@sloop                     ; round over: re-check the ends
@@st:   lodsb                           ; the odd tail byte
        cmp al,13
        je @@stc
        cmp al,10
        je @@lfx                        ; LF: consumed (fix 136: the four
        stosb                           ; identical exit stubs became one
        jmp @@sloop                     ; canonical @@lfx)
@@stc:  cmp si,bx                       ; CR: peek the next byte
        jae @@crhi                      ; block edge / EOF: GetByte
        cmp byte ptr [si],10
        je @@cr4e                       ; CRLF: eat it (canonical)
        jmp @@lfx                       ; CR only (canonical)
@@c1:   cmp ah,10                       ; P1 CR: P2 is ALREADY IN AH (fix
        je @@lfx                        ; 141: the [si-1] reload cost ~13
        jmp @@decf                      ; cycles per CRLF line for nothing)
@@l1:   jmp @@decf                      ; P1 LF: P2 opens the next line
@@c2:   cmp si,bx                       ; P2 CR: peek the next byte
        jae @@crhi                      ; block edge / EOF: GetByte
        cmp byte ptr [si],10
        je @@cr4e                       ; CRLF: eat it (canonical)
        jmp @@lfx                       ; CR only: SI already right
@@l2:   jmp @@lfx                       ; P2 LF: consumed
@@sful: .if (wrapOn)                   ; 2.02: wrap stops at visCols - the
                mov dx,1              ; rest of the logical line becomes the
                jmp @@donef           ; next visual row (no consume pass)
        .endif
        mov ax,bx
        sub ax,si
        mov bp,1                        ; lBuf full: consume the rest
        ; fall through to the consume-only scanner

; --- consume-only scanner: count mode and >capacity tails (fix 54) ---
; Entry: AX = bytes left in the block, SI = first byte, BX = block end.
; The line is not stored, so a "data" half needs no action at all.
@@full: mov cx,ax
        if USE386
        shr cx,2                        ; CX = dwords (fix 79: on the 386
        jz @@t4                         ; the scan reads LODSD and tests
        PADFW label byte                ; 3.00 (267): NOP pad to 4 (the
        PADN = (offset PADFW - offset ORGSTART) AND 3
        PADN = (4 - PADN) AND 3         ; 3.42: the inner "if USE386" is
        db PADN dup(90h)                ; gone - the outer gate repeats it)
@@fw:   mov eax,[si]                    ; fix 160: 4+2 instead of LODSD ~12:
        add si,4                        ; ~20% off the pre-scan. cand =
        mov edx,eax                     ; (v^0A0A0A0Ah)&(v^0D0D0D0Dh) has
        xor eax,0A0A0A0Ah               ; a zero byte exactly when the
        xor edx,0D0D0D0Dh               ; data byte lies in 08h..0Fh (a
        and eax,edx                     ; superset of CR/LF: no false
        lea edx,[eax-01010101h]         ; negatives). Fix 133: EDX = cand-
        not eax                         ; 01010101h while EAX KEEPS cand -
        and eax,edx                     ; the NOT eats the copy move, the
        test eax,80808080h             ; (cand-1)&~cand tail is 3 ops, not
        jz @@fwn                        ; 4, and TEST doubles as the mask
        sub si,4                        ; ~10.6 cycles/byte: the pre-scan
        mov dx,4                        ; of a 385 KB file drops ~30% on
@@dr:   mov al,[si]                     ; fix 160: 4+2 vs LODSB ~12 per
        inc si                          ; re-scanned byte. DX is free here:
        sub al,10                       ; no exit has run, it is still the
        cmp al,3                        ; entry 0 and every exit below
        ja @@drn                        ; writes it before @@dones.
        je @@cr4                        ; CR: the shared peek handler (fix
        test al,al                        ; 135: the JA branch kept the CMP's
        jz @@lfx                        ; flags - the second CMP was dead)
@@drn:  dec dx
        jnz @@dr
@@fwn:  dec cx                           ; fix 134: DEC/JNZ, not LOOP (11
        jnz @@fw                         ; cycles taken on a 386)
        jmp @@t4                        ; the 0-3 residue bytes
        else
        shr cx,3                        ; CX = 8-byte units (fix 67:
        jz @@t4                         ; unroll-8 halves the LOOP toll;
                                        ; fix 87: the unroll and its
                                        ; candidate handlers now live INSIDE
                                        ; the 8086 branch - 1.11 assembled
                                        ; them unreferenced on -3)
@@f8:   mov ax,[si]                     ; fix 161: 14 vs LODSW 16 per pair
        ADD2 si                        ; (P1 = AL, P2 = AH)
        sub al,10
        cmp al,3                        ; P1 in 0Ah..0Dh?
        jbe @@candlo
        sub ah,10
        cmp ah,3                        ; P2 in 0Ah..0Dh?
        jbe @@candhi
        mov ax,[si]                     ; fix 161: 14 vs LODSW 16; P3/P4:
        ADD2 si                        ; the same pair contract
        sub al,10                       ; (AL = P-10, AH = the partner
        cmp al,3                        ; byte, SI past the pair), so the
        jbe @@candlo                    ; shared @@candlo/@@candhi
        sub ah,10                       ; handlers serve all eight halves
        cmp ah,3
        jbe @@candhi
        mov ax,[si]                     ; fix 161: 14 vs LODSW 16. P5/P6
        ADD2 si
        sub al,10
        cmp al,3
        jbe @@candlo
        sub ah,10
        cmp ah,3
        jbe @@candhi
        mov ax,[si]                     ; fix 161: 14 vs LODSW 16. P7/P8
        ADD2 si
        sub al,10
        cmp al,3
        jbe @@candlo
        sub ah,10
        cmp ah,3
        jbe @@candhi
@@next: loop @@f8
        endif
@@t4:   mov ax,bx
        sub ax,si                       ; 0..7 bytes (a VT-heavy round can
        jz @@refill                     ; leave more): byte tail
        mov cx,ax
@@t4b:  lodsb
        sub al,10
        cmp al,3
        ja @@t4n                        ; data: consumed
        je @@cr4                        ; CR: the peek decides the eat
        test al,al                        ; (fix 135: the second CMP was dead
        jz @@lfx                        ; - the JA kept the CMP's flags)
@@t4n:  if USE386
        dec cx                          ; fix 134: DEC/JNZ on -3 (LOOP is
        jnz @@t4b                       ; 11 cycles taken on a 386)
        else
        loop @@t4b                      ; VT/FF: plain data
        endif
        jmp @@refill
@@cr4:  cmp si,bx
        jae @@crhi                      ; block edge / EOF: GetByte peek
        cmp byte ptr [si],10
        je @@cr4e                       ; CRLF: eat it (canonical, 136)
        jmp @@lfx                       ; CR only (canonical, 136)
@@cr4e: inc si                          ; canonical CRLF exit (fix 136):
        mov dx,1                        ; eat the LF, the line ended
        jmp @@donef
        if USE386                      ; fix 87/89: 8086-only candidates
        else
@@candlo:                               ; AL = P1-10 (0..3), AH = P2 orig
        cmp al,3
        je @@crlo                       ; CR at P1: AH decides the CRLF eat
        test al,al
        jz @@lflo                       ; LF at P1: P2 opens the next line
        sub ah,10                       ; VT/FF at P1: data, test P2 too
        cmp ah,3
        jbe @@candhi
        jmp @@next
@@candhi:                               ; AH = P2-10 (0..3), P1 was data
        cmp ah,3
        je @@crh2                       ; CR at P2: peek the next byte
        test ah,ah
        jz @@lfx                        ; LF at P2: consumed with the pair
        jmp @@next                      ; VT/FF: both were data
@@crh2: cmp si,bx                       ; mid-block: peek INLINE (fix 127:
        jae @@crhi                      ; the @@crhi GetByte path parks
        cmp byte ptr [si],10            ; the byte in the unget slot with
        je @@cr4e                       ; bIdx one PAST it - 1.20 left
        jmp @@lfx                       ; curPos 1 byte late there (fix
                                        ; 130 repairs it at @@dones); the
                                        ; INLINE peek never touches bIdx,
                                        ; so it is exact by construction
                                        ; (fix 127's own claim) and stays
                                        ; the fast path; @@crhi only sees
                                        ; the true block edge / EOF. The
@@crlo:                                 ; exits merge into the common
        cmp ah,10                       ; canonicals (fix 136): @@cr4e eats
        je @@lfx                        ; the CRLF pair, @@lfx ends the
        jmp @@decf                      ; line with SI right, @@decf steps
@@lflo:                                 ; SI back onto the partner byte
        dec si
        endif
@@lfx:  mov dx,1                        ; canonical exit (fix 136): the byte
        jmp @@donef                     ; was consumed, SI already sits on
@@decf: dec si                          ; the next line's first byte. The
        mov dx,1                        ; canonical DEC variant serves the
        jmp @@donef                     ; P1 LF / P1-P2 CR-only exits: the
                                        ; 13 duplicated stubs of 1.21
                                        ; became jumps to two canonicals
@@crhi:                                 ; CR at si-1 (P2 or the odd tail)
        mov ax,si
        sub ax,offset bBuf
        mov bIdx,ax                     ; sync for the peek/boundary/EOF
        call GetByte
        jc @@crd2
        cmp al,10
        je @@crd2
        mov hByte,al                    ; not LF: push it back (inline,
        mov hFull,1                     ; fix 56: no UngetByte call)
@@crd2: mov dx,1
        jmp @@dones

@@donef:                                ; fast exit: bIdx = SI-bBuf once
        mov ax,si
        sub ax,offset bBuf
        mov bIdx,ax
        ; fall through
@@dones:                                ; slow exit: bIdx is already exact
        mov byte ptr [di],0
        mov ax,di                        ; the slot's length byte (66):
        sub ax,wDest                     ; AX = chars of this line, stored
        mov bx,wDest                     ; at [slot+255]: WrCntRow jumps
        mov byte ptr [bx+255],al        ; to the window start with one ADD
        if USE386
        movzx eax,word ptr bIdx         ; 3.37: curPos = bBase+bIdx as ONE
        add eax,dword ptr bBase         ; 32-bit add - 3 memory ops vs the
        mov dword ptr curPos,eax        ; pair's 6, and every line read
        else                            ; (walks, paints, counts) pays it
        mov ax,word ptr bBase           ; curPos = bBase+bIdx, once per
        add ax,bIdx                     ; line (fix 37)
        mov word ptr curPos,ax
        mov ax,word ptr bBase+2
        adc ax,0
        mov word ptr curPos+2,ax
        endif
        if USE386
        ; 3.35: the unget adjust as ONE 32-bit DEC (6 bytes vs the pair's
        ; 13, same math - fix 225's borrow). No ECX scratch needed after
        ; all: DEC touches only its operand and flags are dead here.
        cmp hFull,0                     ; fix 130: the unget slot holds
        je @F                           ; the byte AT curPos - GetByte had
        dec dword ptr curPos            ; INC'd bIdx PAST it
        jmp @@unadj
@@:
        else
        cmp hFull,0                     ; fix 130: the unget slot holds
        je @@unadj                      ; the byte AT curPos - GetByte had
        mov ax,word ptr curPos          ; INC'd bIdx PAST it, so fix 127's
        sub ax,1                        ; "exact at the block edge" was off
        mov word ptr curPos,ax          ; by one for every observer (vPos,
        mov ax,word ptr curPos+2        ; CachePos, SeekSoft) while a peek
        sbb ax,0                        ; was pending. 2.02f (fix 225): the
        mov word ptr curPos+2,ax        ; adjust is a REAL 32-bit decrement
        endif                           ; - the 1-word DEC wrapped a curPos
@@unadj:                                ; low word of 0 (bBase+bIdx on a 64
                                        ; KiB boundary) into +FFFF instead
                                        ; of borrowing from the high word:
                                        ; the reader jumped 64 KiB forward
                                        ; at the next SeekSoft. sub/sbb
                                        ; borrows correctly.
        test dx,dx                      ; the exit reason decides the AL
        jz @@eores
        mov ax,1                        ; ended on CR/LF: line read
        jmp @@ret0
@@eores:
        xor ax,ax                       ; EOF: a partial line still counts
        cmp di,wDest                    ; nothing stored = no partial line
        je @@ret0                       ; (one CMP, right for any wDest and
        inc ax                          ; for the store-less count mode)
@@ret0: pop es                          ; restore the caller's ES (60)
        ret
@@refill:
        mov ax,bLen                     ; fix 144: the bIdx sync here was
        add word ptr bBase,ax           ; dead - FillBuf always writes
        adc word ptr bBase+2,0          ; bIdx=0 and both continuations
        call FillBuf                    ; file pointer == bBase (fix 42)
        test ax,ax
        jnz @@rfin                      ; more data: resume the scan
        xor dx,dx                       ; 107: EOF exit reason (the 386
        jmp @@dones                     ; SWAR rounds leave garbage in DX)
@@rfin: xor dx,dx                       ; 3.04: FillBuf saves nothing - the
        mov si,offset bBuf              ; resume zeroes the exit reason and
        jmp @@fx                        ; reloads SI (bIdx = 0 here, 121)
@@slowin:                               ; the unget slot only: byte per byte
                                        ; (STDIN is buffered too, fix 75).
                                        ; 3.04: FillBuf saves nothing, so
                                        ; GetByte's refill clobbers CX and
                                        ; DX - the capacity end rides SI
                                        ; (free here: the fast path reloads
                                        ; it at @@fx) and the EOF arrival
                                        ; zeroes the exit reason itself
        mov si,wDest
        .if (wrapOn)
                add si,visCols          ; 3.23: was LINEWID
        .else
                add si,LBUFCAP
        .endif
@@slowin1:
        call GetByte
        jc @@sleof
        cmp al,10
        je @@slf
        cmp al,13
        je @@scr                        ; CR: peek the next byte (the
        cmp di,si                       ; unget slot may hold it again)
        jae @@swrp
        mov [di],al
        inc di
        jmp @@slowin1                   ; 2.02g (fix 236): @@ssk - a jump to
                                        ; this same jump - is gone
@@sleof: xor dx,dx                      ; EOF: DX was FillBuf's bBuf offset
        jmp @@dones                     ; (garbage) - partial lines count
@@swrp: .if (wrapOn)                    ; 2.02f (fix 226): row full in wrap
                mov hByte,al            ; mode: unget the byte - it opens
                mov hFull,1             ; the next visual row (the non-wrap
                mov dx,1                ; path CONSUMES it, the >capacity
                jmp @@dones             ; tail behavior of fix 54)
        .endif
        jmp @@slowin1
@@slf:  jmp @@crd2                       ; LF: the line ended (fix 136:
                                        ; both @@slowin exits share the
                                        ; canonical @@crd2)
@@scr:  call GetByte                    ; block edge / EOF / STDIN safe
        jc @@scrd
        cmp al,10
        je @@scrd                       ; CRLF: both consumed
        mov hByte,al                    ; fix 7: keep the byte (inline,
        mov hFull,1                     ; fix 56)
@@scrd: jmp @@crd2
RdLine endp

;------------------------------------------------------------------------------
; Draw - dynamic parts only. The title bar and the frame never change,
; they are painted once by Init (fix 18). The first paint costs no file
; I/O: DrwCnt paints the merged buffer for STDIN and for the captured
; view of lines 0..22 (fixes 50/55/85).
;------------------------------------------------------------------------------
Draw proc
        .if (mPres)
                mov ax,2
                int 33h
        .endif
        .if (hexMode)
                call HexDraw
        .else
                call DrwCnt
        .endif
        call DrwBar                     ; 3.42: the shared tail is emitted
        call DrwSt                      ; once (-6 bytes, same order)
        .if (mPres)
                mov ax,1
                int 33h
        .endif
        ret
Draw endp
;------------------------------------------------------------------------------
; WrTxt - write the ASCIZ string DS:SI at ES:DI, attribute in AH.
; SI and DI advance past the terminator.
;------------------------------------------------------------------------------
WrTxt proc
@@t:    lodsb
        test al,al
        jz @@d
        stosw
        jmp @@t
@@d:    ret
WrTxt endp

;------------------------------------------------------------------------------
; DrwHdr - title bar: "4VIEW[386] x.xx - <path\name>" (or STDIN). Painted by
; Init and repainted once the full path is resolved (fix 30). Writes
; title + path and pads the rest of the bar - no full-row clear (38).
;------------------------------------------------------------------------------
DrwHdr proc uses ax cx di si
        mov es,vSeg
        xor di,di
        mov ah,ATTR_HDR
        mov si,offset sHdr1
        call WrTxt
        SRCNAME si
        call WrTxt
        mov ax,A_HDR or ' '
        mov cx,rowLen           ; 3.23: pad to the real row width
        sub cx,di               ; rest of the row in bytes (even)
        shr cx,1
        rep stosw
        ret
DrwHdr endp

;------------------------------------------------------------------------------
; DrwClr - clear the 23 content rows to the desktop color. Needed as a
; separate pass now that the chrome is painted before the file is
; loaded (fix 30). Rows 1..23 are adjacent in the page, so this is ONE
; fill of 3680 bytes instead of 23 row fills (fix 38).
;------------------------------------------------------------------------------
DrwClr proc uses ax cx di
        mov es,vSeg
        mov di,rowLen           ; 3.23: row 1 starts at the real stride
        ; 3.17: runtime height (linesVis is a variable, not a constant)
        mov cx,linesVis
        mov ax,rowLen
        mul cx                          ; AX = linesVis*rowLen
        mov cx,ax                       ; 3.64: the fill value loads AFTER
        mov ax,A_CONT or ' '            ; the MUL - the push/pop park of
        BLKFIL                          ; the 1.x draft is gone (2 bytes,
        ret                             ; both builds)
DrwClr endp

;------------------------------------------------------------------------------
; DrwFrm - left/right borders of the content window (rows 1..23).
; Painted once. Column 78 belongs to DrwBar; there is no bottom border
; any more: the status bar now sits on row 25 (fix 20).
;------------------------------------------------------------------------------
DrwFrm proc uses ax bx cx di
        mov es,vSeg
        mov cx,linesVis
        mov di,rowLen           ; 3.23: real stride; the right border
        mov bx,di               ; sits rowLen-2 bytes into each row
        add bx,rowLen
        SUB2 bx                 ; P497 (3.29): dec/dec on the 8086
        mov ax,A_CONT or 0BAh
        .repeat                         ; one pass, painted at Init (72)
                mov es:[di],ax
                mov es:[bx],ax
                add di,rowLen
                add bx,rowLen
        .untilcxz
        ret
DrwFrm endp

;------------------------------------------------------------------------------
; DrwCnt - repaint the 23 content lines.
; The merged buffer (fix 85) backs the view in every zero-I/O case:
; STDIN (the 46-slot ring holds the last 46 lines, so any view inside
; the scrollback window paints without touching the pipe) and the file
; view-cache hit (fix 63: curLine == vcTop, the slots hold exactly this
; view - Left/Right h-scroll, pop-up close, Home and the captured
; first view of lines 0..22 included) - both paint through RingPaint.
; File mode otherwise (fix 63): every row is parsed straight into its
; vCache slot (wDest), vPos records each start (fix 64) and the view
; becomes the cached one. No MUL (fix 13), BP carries the row base and
; advances by 160. Each line is written once and only the unused tail
; is padded - EOF rows are cleared explicitly.
;------------------------------------------------------------------------------
DrwCnt proc uses ax bx cx dx si di bp
        .if (!isFile)
                call RingPaint          ; STDIN's ring always matches (85)
                ret
        .endif
        .if (vcValid != 0)
                GET32 curLine,ax,dx      ; fix 183's register compare,
                                         ; now the 32-bit pair (2.10,
                CMP32J dx,ax,vcTop,@@scan       ; fix 244; 3.00 (268): the
                call RingPaint                  ; macro - the loads stay,
                ret                             ; the cmp/jne pairs go)
        .endif
@@scan: mov es,vSeg
        SAVEPOS savPos
        ; 3.20: self-heal the anchor: the fill parses from curPos - if
        ; vPos[curLine] is tagged fresh it IS the top's start, so trust
        ; it over the caller's curPos (a stale tag = trust the caller:
        ; every caller is verified to leave curPos on the top)
        mov ax,word ptr curLine
        mov dx,word ptr curLine+2
        mov si,ax
        and si,VPOSN-1
        shl si,2
        cmp word ptr vTag[si],ax
        jne @@cwarm
        cmp word ptr vTag[si+2],dx
        jne @@cwarm
        POS2CUR vPos,si,dx,LOW  ; 3.64: the fold (3.54's dword
                                ; self-heal; LOW keeps the 8086
                                ; store order)
@@cwarm:
        call SeekSoft                   ; caller must leave curPos on the
                                        ; top line (PgDn re-anchors; End/
                                        ; Goto/Home already set curPos)
        mov bx,ringN                    ; 3.17 FIX: vSlot = curLine mod ringN
        MOD32 curLine                   ; curLine+i lands in slot vSlot+i
        mov vSlot,dl                    ; (the ring discipline, fix 63;
                                        ; 2.10 (245): the 32-bit remainder)
        SLOTPTR bx,offset vCache,dl     ; reload BX after MOD32 (divisor)
                                        ; so wDest walks the view slots
        mov ax,word ptr curLine
        and ax,VPOSN-1
        shl ax,2                        ; AX = (curLine and 63)*4 (243: the
        mov dx,ax                       ; low word holds line mod 64)
        mov di,rowLen                   ; 3.23: row 1, column 1 (was 160+2)
        ADD2 di
        mov cx,linesVis
        mov rowCnt,0                    ; 3.00 (269): count the PROVEN
        .repeat                         ; lines - totLines grows below
                mov bp,di               ; BP = content start of this row
                push cx
                mov wDest,bx           ; parse row i straight into its
                                        ; cache slot: no copy pass (63)
                mov si,dx               ; SI indexes the entry (no [DX]
                                        ; on 8086, fix 64) - and parks the
                                        ; cursor while DX computes the tag
                mov ax,linesVis         ; AX = rows done (CX = lines left):
                sub ax,cx               ; linesVis-CX - 3.63: mov/sub replaces
                                        ; the neg/add pair, 2 instructions
                                        ; and 2 bytes less per row, same
                                        ; value and flags (dead: the add
                                        ; below re-sets them)
                add ax,word ptr curLine ; low(row line), CF = carry
                mov dx,word ptr curLine+2
                adc dx,0                ; DX = high(row line)
                mov word ptr vTag[si],ax        ; 3.20: the tag = the line
                mov word ptr vTag[si+2],dx
                VPSTORE si              ; on 8086, fix 64): row i's start
                mov dx,si               ; 3.20: the cursor back into DX
                call RdLine             ; keeps DI on the row start (uses)
                test al,al
                jz @@e
                inc rowCnt
                mov si,bx
                call WrCntRow           ; text + pad the tail (fix 38)
                jmp @@n
@@e:            mov ax,A_CONT or ' '    ; EOF: empty row (fix 46: one
                mov cx,visCols          ; row-base reload less per row)
                rep stosw
@@n:            mov di,bp               ; both paths rejoin here: STOSW
                add di,rowLen           ; left DI mid-row (fix 46b)
                add bx,SLOTSZ
                cmp bx,offset vCache+LINES_VIS*SLOTSZ
                jb @@cwc                 ; fix 153: same UNSIGNED compare,
                mov bx,offset vCache     ; now by opcode for ANY image
@@cwc:                                  ; layout (the .if relied on
                                        ; 0CA07h not fitting SWORD,
                                        ; fix 149)
                add dx,4
                and dx,VPOSN*4-1              ; branchless vPos wrap (fix 96:
                                        ; entries are 4*0..4*31, 128
                                        ; wraps to 0, one instruction
                                        ; less and no compare)
                pop cx
        .untilcxz
        ; 3.00 (269): the paint PROVED the lines curLine..curLine+rowCnt-1
        ; exist - grow totLines to curLine+rowCnt (max, pair compare).
        ; DX is the live vPos index here: only AX/BX/CX touch
        GET32 curLine,ax,cx
        movzx bx, byte ptr rowCnt       ; 3.63: SMART.INC - the 8086 emits
                                        ; the same mov bl/xor bh pair (the
                                        ; 3.62 sweep's AX-only miss)
        add ax,bx
        adc cx,0
        cmp cx,word ptr totLines+2
        ja @@tg
        jb @@tn
        cmp ax,word ptr totLines
        jbe @@tn
@@tg:   SET32 totLines,ax,cx
@@tn:
        ; vPos entry of the line AFTER the bottom row (the next Down's
        ; fast path): curPos is on it now, DX already points there (64)
        mov si,dx                       ; SI indexes (no [DX] on 8086)
        mov ax,word ptr curLine
        add ax,linesVis                 ; low(the below line), CF
        mov cx,word ptr curLine+2       ; CX free: the paint loop ended
        adc cx,0
        mov word ptr vTag[si],ax        ; 3.20: the tag = the line
        mov word ptr vTag[si+2],cx
        VPSTORE si                      ; vPos: the line below the view
        CPY32 vcTop,curLine             ; the cache now holds this view
        mov vcValid,1
        mov wDest,offset lBuf           ; everyone else parses to lBuf
        RESTPOS savPos
        call SeekSoft
        ret
DrwCnt endp

;------------------------------------------------------------------------------
; DrwBar - scrollbar. The only MUL/DIV left divide by VARIABLES (thumb
; mapping is the exact inverse of the click handler) and run once per
; frame; the *160 offsets use shifts (fix 13). 2.10 (fix 247): the
; thumb is curLine*22/(total-23) with BOTH operands 32-bit - the 386
; build runs one native IMUL+DIV (exact), the 8086 build normalizes
; the divisor (NRM32/SHRBY, fix 86's shift) and keeps FastMul 22 +
; DIV r16 (the quotient may sit one cell from the exact thumb on
; >65.535-line files; <= 23-line files are exact as always).
;------------------------------------------------------------------------------
DrwBar proc uses ax bx cx di
        mov es,vSeg
        ; 3.23: the scrollbar column is the LAST column (scrCols-2); its
        ; byte offset rides BX through the three paint passes below.
        movzx   bx, byte ptr scrCols    ; 3.25 (P29) - 3.63: SMART.INC, the
                                        ; 8086 emits mov bl/xor bh (5 bytes
                                        ; either way, flags dead after)
        shl bx,1
        sub bx,4                        ; BX = (scrCols-2)*2
        mov cx,linesVis
        mov di,rowLen
        add di,bx
        mov ax,A_SCRL or 0B0h
        .repeat                         ; the rail: one pass per frame (72)
                mov es:[di],ax
                add di,rowLen
        .untilcxz
        ; 2.02: hex mode computes hexRows = (fileSize+15)/16 then uses
        ; the SAME thumb code as text mode. The old hex branch had a
        ; jbe @@f that jumped to @@hcap (the next @@ label) instead of
        ; the full-thumb @@f in the text section - a label resolution
        ; bug that broke the thumb for small files and complicated the
        ; code for no benefit.
        GET32 totLines,ax,dx
        .if (hexMode)
                HEXROWS                 ; DX:AX = hex rows (2.10/246)
        .endif
        ; DX:AX = effective total (totLines text / hexRows hex)
        test ax,ax
        jnz @@tot
        test dx,dx
        jz @@d                          ; empty: no thumb at all
@@tot:  test dx,dx                        ; 2.10 (243): the pair compare
        jnz @@bar                       ; keeps the "whole file on screen"
        cmp ax,linesVis         ; unsigned: whole file on screen?
        ja @@bar
        ; A short total is a full thumb only when it is FINAL - hex's
        ; HEXROWS is exact from fileSize, and a short STDIN ring keeps
        ; 2.14's behavior (the pipe may just be quiet). But a FILE
        ; whose scan is still running has more lines below: LoadFirst
        ; leaves totLines = 23 for any file, and painting the full
        ; thumb there showed a whole-file bar for a 10 MB file (3.00
        ; bug report). Pin one thumb cell at the top row instead.
        ; 3.41 FIX (the 3.01 regression, both builds): the probe rides
        ; AL now - AX is dead on EVERY path past the "ja @@bar" branch
        ; (the pin, @@f and the empty exit never read it) - because the
        ; old "mov bl,eofSeen" ate BL and the pin's "add di,bx" below
        ; then used BX = BH:00: at 80 columns the cell painted at ROW 1,
        ; COLUMN 0 (over the left border), at 132 columns two cells left
        ; of the rail. 3.01 made the path reachable (the pre-3.01 jz
        ; always went to @@f), so the pin had been mispainted since. With
        ; BX intact the pin is correct - and @@f's BL-rebuild is gone.
        mov al,eofSeen
        or al,hexMode
        jnz @@f
        cmp isFile,0              ; 3.01: mov bl,isFile did NOT set flags
        jz @@f                    ; - the jz tested stale ZF from "or bl,
                                  ; hexMode" (always ZF=1 when both are 0)
                                  ; and always jumped to @@f (full thumb):
                                  ; the bar appeared full at load even
                                  ; though totLines=23 and the scan was
                                  ; not done. cmp sets the flags itself
        mov di,rowLen             ; 3.23: one thumb cell, first content
        add di,bx                 ; row, scrollbar column (BX = the col
                                  ; byte, intact: the probe rides AL, 3.41)
        mov ax,A_THMB or 0DBh
        mov es:[di],ax
        jmp @@d
@@bar:  push bx                 ; 3.41: the column byte rides ONE push/pop
                                ; pair - the divisor and the column share
                                ; BX below (the reason the post-DIV
                                ; rebuild existed); NRM32/SHRBY keep BX,
                                ; the stack keeps it across the divisor
        sub ax,linesVis        ; DX:AX = total - 23 (>= 1 here)
        sbb dx,0
        if USE386
        push dx,ax                      ; 3.09: EBX = DX:AX - the high word goes down FIRST
        pop ebx                         ; (x86 pops the LAST push as the low word)
        mov eax,dword ptr curLine
        movzx ecx,word ptr linesVis
        dec ecx                 ; linesVis-1 (was hardcoded 22)
        mul ecx                 ; EDX:EAX = curLine*(linesVis-1) UNSIGNED
                                ; 64-bit product; MUL, not IMUL - a
                                ; curLine >= 2^31 is negative SIGNED and
                                ; the one-op IMUL would produce the
                                ; signed 64-bit product, garbage for the
                                ; DIV below). No #DE: the quotient
        div ebx                 ; <= 22 fits EAX exactly, fix 247)
        else
        NRM32                   ; SI = the shift, AX = travel >> SI
        push ax                 ; the normalized divisor on the STACK
        GET32 curLine,ax,dx
        SHRBY                   ; AX = curLine >> SI
        mov bx,linesVis
        dec bx                  ; linesVis-1
        mul bx                  ; DX:AX = (curLine>>si) * (linesVis-1)
        pop bx                  ; BX = the normalized divisor
        div bx                  ; AX = thumb row (0..linesVis-1)
        endif
        ; 3.23: DI = (AX+1)*rowLen + the column byte (one MUL per frame -
        ; the fix-13 shift trick only worked for the fixed 160 stride)
        mov di,ax
        mov ax,rowLen
        mul di                          ; DX:AX = row*rowLen (row < 60: DX=0)
        mov di,ax
        add di,rowLen                   ; content row (thumb row 0 = row 1)
        pop bx                          ; 3.41: the column back - no rebuild
        add di,bx
        mov ax,A_THMB or 0DBh
        mov es:[di],ax
        jmp @@d
@@f:    mov cx,linesVis                ; file fits the window: full thumb
        mov di,rowLen
        add di,bx                       ; 3.41: BX is intact here too - the
                                        ; probe rides AL, the 3.23 rebuild
                                        ; ("bl was eaten by the probe") is
                                        ; gone: 11 bytes less on the 8086,
                                        ; 10 on the 386
        mov ax,A_THMB or 0DBh
        .repeat
                mov es:[di],ax
                add di,rowLen
        .untilcxz
@@d:    ret
DrwBar endp

;------------------------------------------------------------------------------
; DrwSt - status bar on row 25 (fix 20). Builds stBuf with ES=DS first
; (fix 4), then PaintStat paints it. 2.10 (fixes 247/251): every line
; number is the 32-bit pair through U2A32 (the 16-bit U2A truncated
; counts past 65.535) and the percent is curLine*100/totLines on
; 32-bit operands - native MUL+DIV r32 on the 386 (MUL, not IMUL: a
; curLine >= 2^31 is negative SIGNED), the fix-86 normalized divisor
; + FastMul 100 + DIV r16 on the 8086 (display +-1 on >65.535-line
; files). 1.06 (fix 47): when the horizontal window has moved, the
; column "C<n>" is appended before the key hints. 3.00: while a
; file's scan is still running the count gets a '+' (the total is
; not final) - the key hints always stay.
;------------------------------------------------------------------------------
DrwSt proc uses ax bx dx si di       ; 3.71: CX dropped - the body never
                                     ; touches it (one dead push/pop less
                                     ; per status repaint)
        push ds
        pop es                          ; ES=DS: stBuf is a data buffer
        .if (hexMode)                   ; 2.02: hex mode shows byte offset
                mov di,offset stBuf     ; and byte-based percentage, not
                mov si,offset sOff      ; text line numbers
                call Cpy
                ; byte offset = curLine << 4. 2.10 (247): the pair
                ; shift replaces FastMul 16, whose 16-bit AX contract
                ; would truncate the high word of curLine (the 386
                ; build takes the one 32-bit shl; the offset always
                ; fits 32 bits: curLine <= hexRows <= fileSize/16)
                if USE386
                mov     eax,dword ptr curLine
                shl     eax,4
                shld    edx,eax,16      ; DX:AX = curLine*16 for U2A32
                else
                GET32 curLine,ax,dx
                shl ax,1
                rcl dx,1
                shl ax,1
                rcl dx,1
                shl ax,1
                rcl dx,1
                shl ax,1
                rcl dx,1
                endif
                call U2A32              ; 32-bit decimal
                mov al,'/'
                stosb
                GET32 fileSize,ax,dx
                call U2A32
                mov ax,'  '
                stosw
                ; percentage = curLine*100 / hexRows. 3.18: the divisor
                ; is the DX:AX this path passes (hexRows) - the 3.17 block
                ; loaded totLines instead and the hex percent used the
                ; TEXT line count. The bottom->100 rule is text-only.
                HEXROWS                 ; DX:AX = hex rows (2.10/246)
                test ax,ax
                jnz @@pcalx             ; empty file: no percent
                test dx,dx
                jz @@np
                jmp @@pcalx
        .endif
        mov di,offset stBuf
        mov si,offset sLn
        call Cpy
        GET32 curLine,ax,dx
        add ax,1                ; 2.10 (251): the 1-based line number
        adc dx,0                ; through the pair add + U2A32 (the
        call U2A32              ; 16-bit inc wrapped past 65.535)
        mov al,'/'
        stosb
        .if (isFile && !eofSeen)        ; 3.02c: total unknown → "?"
                mov al,'?'
                stosb
        .else
                GET32 totLines,ax,dx
                test ax,ax              ; 3.01: "or ax,dx" clobbered AX
                jnz @@shv
                test dx,dx
                jnz @@shv
                .if (!isFile)           ; STDIN: running estimate
                        GET32 curLine,ax,dx
                        add ax,linesVis
                        adc dx,0
                .endif
@@shv:          call U2A32
        .endif
        mov ax,'  '
        stosw
        .if (isFile && !eofSeen)
                jmp @@np                ; total unknown: no percent
        .endif
        GET32 totLines,ax,dx
        test ax,ax
        jnz @@pbt
        test dx,dx
        jz @@np                 ; no lines: no percent
@@pbt:  ; 3.18: the bottom->100 rule runs ONLY when the total is FINAL
        ; (eofSeen). While a pipe loads, totLines is the DISCOVERED-so-far
        ; frontier - the view bottom always touches it, so the 3.17 rule
        ; pinned the gauge at 100% for the whole load ("la barra de
        ; progreso siempre se queda en 100 cuando carga"). With the total
        ; final the rule is the 3.17 fix: the last page of the file shows
        ; 100% instead of the top-line percentage. Loading a pipe falls
        ; through to the plain curLine*100/totLines gauge.
        .if (eofSeen)
                GET32 curLine,ax,dx
                add ax,linesVis
                adc dx,0
                cmp dx,word ptr totLines+2
                ja @@p100
                jb @@pb1
                cmp ax,word ptr totLines
                jae @@p100
@@pb1:  .endif
        GET32 totLines,ax,dx    ; the divisor pair again (the test above
                                ; clobbered AX/DX; 247's block needs the
                                ; divisor in DX:AX at @@pcalx)
        ; fall through: DX:AX = the divisor (totLines text / hexRows hex)
@@pcalx:
        if USE386
        push dx,ax
        pop ebx                 ; EBX = the divisor (247's push/pop keeps it
                                ; clear of FastMul's BX clobber)
        mov eax,dword ptr curLine
        mov ecx,100
        mul ecx                 ; EDX:EAX = curLine*100
        div ebx                 ; EAX = percent (quotient fits: the divisor
                                ; is >= curLine, so EDX of the product is
                                ; < EBX - no #DE)
        else
        NRM32
        push ax
        GET32 curLine,ax,dx
        SHRBY
        FastMul 100
        pop bx
        div bx                  ; AX = percent, <= 100 (divisor >= curLine)
        endif
        jmp @@pout
@@p100: mov ax,100
@@pout:
        call U2A
        mov al,'%'
        stosb
@@np:   .if (hPos)                      ; horizontal window moved (47)
                mov al,'C'
                stosb
                mov al,' '
                stosb
                mov ax,hPos
                inc ax
                call U2A
        .endif
        mov si,offset sKey
        call Cpy
        call PaintStat                  ; 3.64: the NUL store after Cpy is
                                        ; gone - Cpy copies sKey's own NUL
                                        ; and parks DI ON it (fix 113), so
                                        ; the second store rewrote a 0 with
                                        ; a 0 on every status repaint
        call ShowProg                   ; 3.26: the gauge rides EVERY status
                                        ; repaint - DrwUp1/DrwDn1 end in
                                        ; DrwSt (single-row moves update
                                        ; it), Draw repaints via DrwSt
                                        ; (full repaints), and the paint
                                        ; order is pad-then-gauge so the
                                        ; full-row pad cannot wipe it
        ret
DrwSt endp

;------------------------------------------------------------------------------
; PaintStat - paint stBuf on row 25: text first, then pad the rest of
; the row (no separate clear, fix 38). (Split out of DrwSt so StatLoad
; can show "Loading ..." with the same look, fix 30.)
;------------------------------------------------------------------------------
PaintStat proc uses ax cx di si
        mov es,vSeg
        ; 3.17: status row = linesVis + 1
        mov ax,linesVis
        inc ax
        mov cx,rowLen
        mul cx                          ; AX = status_row * rowLen (3.23)
        mov di,ax
        push di                         ; save start of status row
        mov ax,A_STAT or ' '
        stosw                           ; column 0
        mov si,offset stBuf
        mov ah,ATTR_STAT
        call WrTxt
        ; pad the remainder of the status row (3.23: real width) UP TO
        ; the gauge column: 3.24 - the pad used to run to the row end and
        ; PaintStat runs AFTER ShowProg in Draw (DrwCnt's tail paints the
        ; gauge, then Draw's DrwSt wiped it with spaces - the gauge died
        ; on every full repaint). The gauge column belongs to ShowProg.
        pop bx                          ; BX = start of status row
        add bx,rowLen                   ; 3.26: pad to the row END again -
        mov cx,bx                       ; the 3.24 pad stopped at the gauge
        sub cx,di                       ; column, so cols 58 and scrCols-1
        shr cx,1                        ; were NEVER painted and real DOS
        mov ax,A_STAT or ' '            ; showed stale shell text there
        rep stosw                       ; (the stray 'S' screenshot). The
        ret                             ; gauge paints AFTER DrwSt now, a
PaintStat endp                          ; full pad cannot wipe it anymore

;------------------------------------------------------------------------------
; AdvRow - advance a row pointer to the next pop-up row. The advance
; rowLen-4-2*BP (BP = text width) is recomputed into CX on every use: CX is
; dead or stack-saved at every call site, and the macro reads NO memory
; operand, so it is independent of DS - the save loop runs with DS
; pointing at the VIDEO page (1.04 draft loaded rowAdv from memory there
; and picked up the advance from the screen contents). 1.03's version
; did "mov ax,bp" and destroyed the cell attribute in AH, so the whole
; box below the top border came out black on black (fix 33).
; 3.23: the stride is variable - the default expansion reads rowLen
; (ONLY for DS=data call sites); SaveBox passes a register preloaded
; before its DS switch (AX survives the loop body there).
AdvRow  macro reg,adv
        ifnb <adv>
        mov cx,adv              ; preloaded advance (DS=video sites)
        else
        mov cx,rowLen           ; 3.23: DS must be the data segment
        sub cx,4
        endif
        sub cx,bp
        sub cx,bp
        add reg,cx
        endm

;------------------------------------------------------------------------------
; PopUp - generic pop-up box: green background, white letters (fix 21),
; double-line border, used by F1 (help) and F10 (about, fix 29). The
; region under the window is saved and put back afterwards, so the view
; is not disturbed and no redraw is needed. The window is centered; its
; corner offset is computed once (popOff) and reused by the save, draw
; and restore passes.
; Input: BX = offset of the line table, CX = line count, DX = text
; width in columns. Waits for a key with ReadKey (BIOS ring at 0040h,
; INT 28h while idle, fixes 25/26). Returns AL=0: no repaint needed.
; BP carries the text width across the subroutines because DS points
; to video while the region is saved.
;------------------------------------------------------------------------------
PopUp proc uses bx cx dx si di bp
        mov bp,dx                       ; BP = text width
        mov popLines,cx
        movzx   ax, byte ptr scrCols    ; 3.23: (scrCols-2-(w))/2 (P29) - the
                                        ; -2 is the pair of box borders;
                                        ; SMART.INC: 386 native, mov/xor on 8086
        SUB2 ax                 ; pair of box borders, kept centered
        sub ax,bp               ; (P497: dec/dec on the 8086)
        shr ax,1
        mov popCol,ax
        movzx   ax, byte ptr scrRows    ; 3.23: ((scrRows-4)-lines)/2 (P29)
                                        ; (was (21-lines)/2 on fixed modes) -
                                        ; SMART.INC: 386 native, mov/xor on 8086
        sub ax,4
        sub ax,cx
        shr ax,1
        mov popRow,ax
        PopCorner
        .if (mPres)
                mov ax,2
                int 33h                 ; hide the mouse over the window
        .endif
        mov dx,popLines
        add dx,4                        ; rows = lines + 4
        SaveBox
        ; draw the window (ES=video). AH carries ATTR_POP through the
        ; whole draw: nothing clobbers AX any more (fix 33).
        mov es,vSeg                     ; 3.34: the direct form - BoxTop/
        mov di,popOff                   ; PopLine never read AX, -1 byte
        BoxTop
        xor si,si                       ; blank row
        call PopLine
        mov cx,popLines                 ; BX still holds the line table
@@ln:   push cx
        mov si,[bx]
        call PopLine
        ADD2 bx
        pop cx
        loop @@ln
        xor si,si                       ; blank row
        call PopLine
        BoxBot
        ; wait for any key (BIOS ring, INT 28h while idle)
        call ReadKey
        RestBox popLines, 4               ; rows = lines + 4 (fix 33: DS data)
        .if (mPres)
                mov ax,1
                int 33h
        .endif
        pop es
        xor al,al                       ; screen unchanged: no redraw
        ret
PopUp endp

;------------------------------------------------------------------------------
; PopLine - one window row: 0BAh + text padded to BP chars + 0BAh.
; DS:SI = ASCIZ line, SI=0 -> blank row. DI = video pointer, advanced
; to the next row. AH is re-armed here so the attribute can never be
; lost to a future helper clobber (fix 33).
;------------------------------------------------------------------------------
PopLine proc
        mov ah,ATTR_POP
        mov al,0BAh
        stosw
        mov cx,bp                       ; text width (passed in BP)
        test si,si
        jz @@pad
@@c:    lodsb
        test al,al
        jz @@pad
        stosw
        loop @@c
        jcxz @@cl                       ; exactly BP chars: row done
@@pad:  mov ax,A_POP or ' '
        rep stosw                       ; the remaining cells in one REP
@@cl:   mov al,0BAh
        stosw
        AdvRow di
        ret
PopLine endp

;------------------------------------------------------------------------------
; Done - close the file and put the screen and the cursor back exactly
; as they were when 4VIEW started (fix 22). When Init forced mode 3
; (fix 71) the user's mode is set back instead of the text-page copy:
; the original page content is unrecoverable either way, the mode set
; at entry already cleared it. The handle is closed only
; when the file was really opened: the open-error path runs Done with
; isFile=1 and hFile=0, and closing handle 0 would kill STDIN (fix 30).
;------------------------------------------------------------------------------
Done proc
        .if (mPres)
                mov ax,2
                int 33h                 ; hide the mouse sprite first
        .endif
        .if (svForced)                  ; the mode was forced at entry (71)
                xor ah,ah               ; put the user back in their mode
                mov al,svMode
                int 10h
        .else
                mov es,vSeg
                mov si,offset svScr
                xor di,di
                movzx ax,byte ptr scrRows    ; SMART.INC: 386 native; the
                                             ; 8086 keeps a same-size mov/xor
                                             ; pair (3.62: xor/mov -> mov/xor)
                mov cx,rowLen           ; 3.23: variable stride
                mul cx
                mov cx,ax
                BLKCP                   ; original screen back (full height)
        .endif
        mov ah,1
        mov cx,svShape
        int 10h                         ; original cursor shape
        mov ah,2
        mov bh,svPage
        mov dx,svCurs
        int 10h                         ; original cursor position
        ; 3.38/3.73: flush BIOS keyboard ring (head=tail=001Eh) so
        ; keys queued during walks do not type into the shell;
        ; clear Break latch (0040:71 bit 7).
        push ds
        xor ax,ax
        mov ds,ax
        mov word ptr ds:[0041Ah],001Eh
        mov word ptr ds:[0041Ch],001Eh
        and byte ptr ds:[00471h],7Fh
        pop ds
        mov ax,3301h                    ; 3.38: \^C flag back - always:
        mov dl,svBreak                  ; even "was off" must be re-stated,
        int 21h                         ; Init turned it off unconditionally
        .if (hFile)
                mov bx,hFile
                mov ah,3Eh
                int 21h
        .endif
        ; 3.77: the STDIN spill's temp goes away at exit - the handle is
        ; closed above (a DOS unlink of an open file fails or leaves the
        ; data depending on the flavor, so the order matters), the flag
        ; says the path is OURS, and AH=41h removes it. The name lives in
        ; sTmpNam, NOT fName - FullPath may have rewritten fName to the
        ; fully qualified path, which AH=41h would still resolve, but the
        ; original name is the honest one (a CWD change mid-session - the
        ; F10 shell escape is gone, but a DOS-box drag/drop can - would
        ; make the qualified path stale while the relative name keeps
        ; pointing at the file we made, and a FAILED unlink of a foreign
        ; path is worse than a leftover temp).
        .if (spillDel)
                mov dx,offset sTmpNam
                mov ah,41h
                int 21h
        .endif
        ; 3.55: mouse back ON before exit. Init did AX=1 (show) when the
        ; driver was present; the paint paths hide/show around VRAM writes
        ; but a final AX=2 hide left the software cursor suppressed. Some
        ; drivers (esp. older ones) only redraw on the next packet after
        ; an explicit show - leave the session the way we found it.
        .if (mPres)
                mov ax,1
                int 33h
        .endif
        ret
Done endp

;------------------------------------------------------------------------------
; ShowHelp - the help shown without parameters (-h, /?, no file). The
; same helpTab lines the F1 window draws (fix 21). It prints and exits
; WITHOUT waiting for a key (fix 28).
;------------------------------------------------------------------------------
ShowHelp proc
        mov bx,offset helpTab
        mov cx,HLP_N
        .repeat                         ; 2.02g (fix 238): the push cx/pop
                mov si,[bx]             ; cx/dec cx per line guarded CX
                .while (byte ptr [si])  ; against a body that only runs
                        lodsb           ; INT 21h AH=02h (which preserves
                        mov dl,al       ; CX) and LODSB - dead weight;
                        mov ah,2        ; the loop is DEC/JNZ at the
                        int 21h         ; bottom now (.untilcxz)
                .endw
                mov dl,13
                mov ah,2
                int 21h
                mov dl,10
                mov ah,2
                int 21h
                ADD2 bx
        .untilcxz
        ret
ShowHelp endp

;------------------------------------------------------------------------------
Cpy proc
@@c:     lodsb
        stosb                   ; copy the NUL too, then put DI back on
        test al,al                ; it: the same result as the .while
        jnz @@c                 ; (fix 113), 4 instructions per char
        dec di
        ret
Cpy endp

;------------------------------------------------------------------------------
; U2A - unsigned AX -> decimal ASCIZ at ES:DI.
; 386+ (fix 169): five DIV bx (one per digit). DIV r/m16 costs 14-22
; cycles on a 386 - cheaper than the fix 13 shift chain (10+ shifts
; plus the .while correction loop) and far simpler.
; 8086 (fix 13): division by 10 with shifts and adds
; (q = ((x>>1)+(x>>2) + corrections) >> 3, exact for the whole 16-bit
; range): on a real 8086 SHL costs ~2 cycles while DIV r/m16 costs
; ~144-162 - the chain wins by ~6x. The >>8 step copies AH into AL
; instead of eight one-bit shifts (fix 38).
; Both paths push digits AH=0 (fix 148: one pop feeds the digit
; straight into the string), most-significant first.
;------------------------------------------------------------------------------
U2A proc uses bx cx dx si
        if USE386
        mov bx,10                       ; divisor
        xor cx,cx                       ; digit count
@@d3:   xor dx,dx                       ; DX:AX = 0:quotient-so-far
        div bx                          ; AX = quotient, DX = remainder (0..9)
        push dx                         ; the digit (AH=0 on the push)
        inc cx
        test ax,ax                        ; quotient = 0? done
        jnz @@d3
@@o3:   pop ax                          ; fix 148: the digits are pushed
        add al,'0'                      ; with AH=0 - one pop feeds the
        stosb                           ; digit straight into the string
        loop @@o3
        ret
        else
        mov bx,ax                       ; BX = value
        xor cx,cx                       ; digit count
@@d:    mov ax,bx
        shr ax,1
        mov si,ax
        shr ax,1
        add si,ax                       ; (x>>1)+(x>>2)
        mov ax,si
        shr ax,4
        add si,ax
        mov ax,si
        movzx ax,ah                     ; AX = SI>>8 without 8 shifts (3.62:
                                        ; SMART.INC emits mov/xor on the 8086)
        add si,ax
        shr si,3                        ; approximate quotient
        mov ax,si
        shl ax,1
        mov dx,ax                       ; 2q
        shl ax,2                        ; 8q (2q doubled twice)
        add ax,dx                       ; 10q
        mov dx,ax
        mov ax,bx
        sub ax,dx                       ; remainder candidate
        .while (ax>=10)                 ; correct the approximate quotient
                sub ax,10
                inc si
        .endw
        mov bx,si                       ; quotient for the next digit
        push ax
        inc cx
        mov ax,bx
        test ax,ax
        jnz @@d
@@o:    pop ax                          ; fix 148: the digits are pushed
        add al,'0'                      ; with AH=0 - one pop feeds the
        stosb                           ; digit straight into the string
        loop @@o
        ret
        endif
U2A endp

;------------------------------------------------------------------------------
; U2A2 - AX = 0..99 as TWO decimal digits at ES:DI (3.14: the file date/time
; of ShowInfo; U2A printed "12:5" for 12:05). AAM splits AL into AH=tens,
; AL=units (AH is not read); the swap puts the tens first in memory.
;------------------------------------------------------------------------------
U2A2 proc
        aam
        xchg al,ah
        add ax,3030h
        stosw
        ret
U2A2 endp

;==============================================================================
; 2.00 NEW PROCS
;==============================================================================

PopAsk proc uses bx dx si di bp
        mov askMax,cx
        mov word ptr askBuf,di
        mov word ptr askCnt,0
        mov bp,40
        movzx   ax, byte ptr scrCols    ; 3.23: (scrCols-2-40)/2 (P29), the
                                        ; -2 = the box borders; SMART.INC:
                                        ; 386 native, mov/xor on the 8086
        SUB2 ax                 ; P497 (3.29): dec/dec on the 8086
        sub ax,bp
        shr ax,1
        mov popCol,ax
        movzx   ax, byte ptr scrRows    ; 3.23: ((scrRows-4)-4)/2 (P29)
                                        ; (was 8 on the fixed 25-row mode) -
                                        ; SMART.INC: 386 native, mov/xor on 8086
        sub ax,8
        shr ax,1
        mov popRow,ax
        PopCorner
        .if (mPres)
                mov ax,2
                int 33h
        .endif
        mov dx,4
        SaveBox si                      ; fix 173: the prompt pointer rides the loop
        mov es,vSeg                     ; 3.34: the direct form - BoxTop and
        mov di,popOff                   ; the row paints never read AX, -1 byte
        BoxTop
        mov ah,ATTR_POP
        mov al,0BAh
        stosw
        mov cx,bp
@@pl:   mov al,[si]
        test al,al
        jz @@pd
        stosw
        inc si
        loop @@pl
@@pd:   mov al,' '
        rep stosw
        mov al,0BAh
        stosw
        AdvRow di
        mov ah,ATTR_POP
        mov al,0BAh
        stosw
        mov ax,A_POP or ' '
        mov cx,bp
        rep stosw
        mov al,0BAh
        stosw
        AdvRow di
        mov ah,ATTR_POP
        BoxBot
        ; 3.21: the caret for the input row: show it (Init left the
        ; cursor hidden) and park it at the end of the (still empty)
        ; text - AskPaint repaints the empty row identically AND sets
        ; the position; every keystroke and backspace re-parks it
        mov ah,1
        mov cx,0607h                    ; the classic underline shape
        int 10h                         ; show the cursor
        call AskPaint
@@in:   call ReadKey
        .if (al==0Dh)                   ; 2.02g (fix 237): one .if chain -
                jmp @@done              ; the same compares in the same
        .elseif (al==1Bh)               ; order (Enter, ESC, Backspace,
                mov word ptr askCnt,0   ; insert), no jmp between blocks
                jmp @@done
        .elseif (al==8)
                mov ax,word ptr askCnt
                test ax,ax
                jz @@in
                dec word ptr askCnt
                call AskPaint
                jmp @@in
        .elseif (al==0)                   ; 3.09: F-keys/arrows arrive as AL=0 and
                jmp @@in                   ; were stored as NUL pattern characters
        .else
                mov dl,al                   ; fix 186: park the CHARACTER - 2.00
                mov ax,word ptr askCnt     ; loaded askCnt into AX first, so the
                cmp ax,askMax              ; "mov [bx],al" store wrote the COUNTER
                jae @@in                   ; (00 01 02 ...) instead of the typed
                mov bx,word ptr askBuf    ; text: every search pattern and every
                add bx,ax                  ; goto number was garbage
                mov [bx],dl
                inc word ptr askCnt
                call AskPaint
        .endif
        jmp @@in
@@done: mov ah,1
        mov cx,2000h                    ; 3.21: the prompt is over - hide
        int 10h                         ; the caret again (Done restores
                                        ; the user's own shape at exit)
        mov cx,word ptr askCnt
        mov bx,word ptr askBuf
        add bx,cx
        mov byte ptr [bx],0
        RestBox 4
        .if (mPres)                   ; show the mouse BEFORE snapping CX:
                mov ax,1              ; 2.02: INT 33h AX=1 should preserve CX
                int 33h               ; but some clone drivers are sloppy -
        .endif                        ; reload the count LAST so it is safe
        mov cx,word ptr askCnt        ; fix 188: AdvRow leaves 156-2*BP in CX
                                        ; - 2.00 returned that instead of the
                                        ; count, so srLen took garbage values
        pop es
        ret
PopAsk endp

;------------------------------------------------------------------------------
; AskSrch (3.09) - the body of ASKSEARCH. SI = prompt, BL = back, BH = kase.
; The pattern is typed into askTmp and copied to srPat only when it is not
; empty: 3.08 typed straight into srPat, so ESC at a prompt wrote a NUL at
; srPat[0] and the next F3 searched a dead pattern. A caseless pattern is
; folded to upper case HERE, once, so MatchStr folds only the text.
; Returns AL = DoSearch's repaint flag (0 for an empty prompt).
;------------------------------------------------------------------------------
AskSrch proc
        .if (hexMode)                   ; 3.42: NO text search in hex view -
                xor al,al               ; the rows are 16-byte windows, not
                ret                     ; CR/LF lines: the match's text line
        .endif                          ; would repaint an unrelated hex row
        mov di,offset askTmp            ; (the F3 repeat is guarded in
        mov cx,31                       ; DoSearch; the pattern stays armed
        call PopAsk                     ; uses bx: BL/BH survive for the next
                                        ; text session)
        xor al,al                       ; empty prompt: no repaint (232)
        test cx,cx
        jz @@x
        mov srLen,cx
        mov srBack,bl
        mov srCase,bh
        mov srValid,1
        mov si,offset askTmp
        mov di,offset srPat
@@cp:   mov al,[si]                     ; the copy includes the NUL
        inc si
        test bh,bh
        jnz @@st                        ; case-sensitive: verbatim
        cmp al,'a'
        jb @@st
        cmp al,'z'
        ja @@st
        sub al,20h
@@st:   mov [di],al
        inc di
        test al,al
        jnz @@cp
        call DoSearch                   ; AL=1 only on a real reposition
@@x:    ret
AskSrch endp

AskPaint proc uses ax bx cx dx si di
        mov es,vSeg
        mov di,popRow
        ADD2 di
        ; 3.29 FIX (the "queda basura cuando se cierra un popup" report):
        ; the input row's address multiplied by the FIXED 160-byte
        ; stride (shl 5 + shl 2 + add) - a leftover of the pre-3.23
        ; fixed 80-column layout every other painter had already
        ; dropped. The box is laid out with the real rowLen
        ; (PopCorner), so on any 81..132-column mode AskPaint painted
        ; the prompt text at a DIFFERENT address than the box: outside
        ; the popSave rectangle RestBox puts back, and every keystroke
        ; left ATTR_POP cells behind that the close never restored (the
        ; trash on screen after the popup). rowLen mul now - the same
        ; one-MUL-per-call shape the other 3.23 sites use; the product
        ; fits 16 bits (row < 60, rowLen <= 264).
        mov ax,rowLen
        mul di                          ; AX = row*rowLen (DX dead here)
        mov di,ax
        mov ax,popCol
        inc ax
        shl ax,1
        add di,ax
        mov bx,word ptr askBuf
        xor si,si                       ; 2.02g (fix 242): xor (2 bytes) for
        mov ah,ATTR_POP                 ; the mov si,0 it replaces
        mov dx,word ptr askCnt          ; 2.02f (fix 223): paint EXACTLY the
        mov cx,dx                       ; typed chars - the NUL terminator
        test cx,cx                        ; 2.14 (262): jcxz @@bl died in the
        jz @@bl                         ; 386 build (A2075 "too far by 3"):
                                        ; ASMC's multi-pass sizing of a
                                        ; forward JCXZ misjudges the +8
                                        ; distance under SMART v3.x renames
                                        ; and JCXZ has no near form. or/jz
                                        ; rides the __Jcc extended form;
                                        ; flags are dead after the mov.
@@l:    mov al,[bx+si]                  ; old scan-to-NUL repainted STALE
        stosw                           ; bytes after a backspace and kept
        inc si                          ; characters of a previous prompt
        loop @@l                        ; when the buffer (srPat) was reused
@@bl:   mov cx,40                       ; with a shorter text; then pad
        sub cx,dx                       ; the rest of the 40-cell field
        mov al,' '
        rep stosw
        ; 3.21: park the cursor at the end of the typed text (the caret
        ; the user asked for): row popRow+2 (the input row), column
        ; popCol+1+askCnt - past the left border plus the typed chars
        mov dh,byte ptr popRow
        ADD2 dh                         ; 3.32: DH = the input row (was
                                        ; inc/inc - 1 byte shorter on the
                                        ; 386, same 4 clocks on the 8086;
                                        ; flags dead: the mov ah,2 below
                                        ; reloads them anyway)
        mov dl,byte ptr popCol
        inc dl                          ; DL = past the left border
        mov al,byte ptr askCnt
        add dl,al                       ; DL = the first free cell (<= 51:
                                        ; popCol = 19, askMax <= 31)
        xor bh,bh                       ; the page the app draws on
        mov ah,2
        int 10h                         ; set the cursor position
        ret
AskPaint endp

;------------------------------------------------------------------------------
; AtoU32 - unsigned decimal at DS:SI -> DX:AX, CF=1 when no digit was
; typed. 2.10 (fix 250): replaces the 2.00 AtoU (16-bit, whose only
; caller this became-again) because a Goto can now name any line of a
; >65.535-line file - and the 16-bit parse WRAPPED a typed "100000"
; into 34464, jumping to a line nobody asked for. The accumulator is
; the CX:BX pair and the parse SATURATES instead of wrapping: once the
; high word passes 0FFFh the *10 would leave 32 bits, so the value
; sticks at 0FFFFh:0FFFFh and the caller's clamp (totLines-23, floored
; at 0) lands on the file's last top line - "go to the end". Below the
; saturation point (0x9FFF_FFFF) every value parses EXACTLY: hi <=
; 0FFFh makes hi*10 <= 40950 (fits AX) and hi(lo*10) <= 9, so the two
; 16-bit MULs never lose a bit. The 386 build keeps the whole
; accumulator in EAX (movzx byte loads, one imul). DX IS THE RESULT'S
; HIGH WORD, so it stays OUT of the uses list: a "uses dx" epilogue
; would pop the caller's DX over the return value (the fix-186 trap,
; caught by the 2.10 Unicorn battery - the machine test read DX=0 on
; every parse). AX is scratch by convention, BP counts the typed
; digits for the CF contract (a typed "0" still reports
; digits-present, fix 240's note), and the digit/pointer parking uses
; the stack - DX is pure MUL scratch inside the loop.
;------------------------------------------------------------------------------
AtoU32 proc uses bx cx si di bp
        if USE386
        xor eax,eax             ; EAX = the value parsed so far
        xor bp,bp               ; BP = digits typed
        mov edi,10              ; the multiplier (native imul)
@@l3:   movzx edx,byte ptr [si]
        cmp dl,'0'
        jb @@d3
        cmp dl,'9'
        ja @@d3
        inc bp
        cmp eax,0FFFFFFFh       ; *10 would leave 32 bits past this
        jbe @@m3
        or eax,-1               ; saturate (3.09 P35: 4 bytes, flags dead) (the clamp reads it as
        inc si                  ; "the last top line")
        jmp @@l3
@@m3:   sub edx,'0'             ; EDX = the digit (0..9, zero-high)
        imul eax,edi            ; EAX = acc*10 (exact under the cap)
        add eax,edx             ; + the digit
        inc si
        jmp @@l3
@@d3:   shld edx,eax,16         ; DX:AX = the value (AX keeps the low
        test bp,bp                ; word: the movzx adds never set it)
        stc
        jz @@e3
        clc
@@e3:   ret
        else
        xor bx,bx               ; CX:BX = the value parsed so far
        xor cx,cx
        xor bp,bp               ; BP = digits typed
@@l:    mov al,[si]
        cmp al,'0'
        jb @@d
        cmp al,'9'
        ja @@d
        inc bp                  ; a digit was typed (fix 240's count)
        cmp cx,0FFFh            ; *10 would leave 32 bits past this
        jbe @@mul
        mov cx,0FFFFh           ; saturate (the clamp reads it as
        mov bx,0FFFFh           ; "the last top line")
        inc si
        jmp @@l
@@mul:  sub al,'0'
        xor ah,ah               ; AX = the digit
        push ax,si              ; parked while the multiply runs - so is
                                ; the string cursor
        mov si,10
                                ; 3.00 (268): the HIGH word multiplies
                                ; through FastIMul 10 - CX <= 0FFFh
                                ; under the saturate cap, so the
                                ; product <= 40950 fits exactly and
                                ; MUL's DX:AX dance is pure overhead
                                ; (FastIMul's scratch is DX, SI lives)
        FastIMul di,cx,10
        mov ax,bx
        mul si                  ; DX:AX = lo*10 (DX = hi(lo*10) <= 9).
                                ; The LOW word KEEPS MUL: lo*10 needs
                                ; 20 bits, and FastIMul (which drops
                                ; the high half) would lose the carry
                                ; into the high word - "100000" parsed
                                ; as 34464
        add di,dx               ; DI = new hi (<= 40959, fits)
        pop si,dx               ; the string cursor back, then the digit
        add ax,dx               ; new lo (CF = the carry into hi)
        adc di,0
        mov cx,di               ; acc = CX:BX updated
        mov bx,ax
        inc si
        jmp @@l
@@d:    mov ax,bx               ; DX:AX = the value (the 2.00 AtoU
        mov dx,cx               ; contract gains the high word)
        test bp,bp
        stc
        jz @@e
        clc
@@e:    ret
        endif
AtoU32 endp


U2A32 proc uses ax bx cx dx si
        if USE386
        ; 3.16: native 32-bit divide - one DIV r32 per digit instead of
        ; the two-DIV r16 pair (the high word first, then the low with
        ; the remainder riding DX). U2A32 runs 2-3 times per status
        ; repaint, so the ~15 cycles per digit add up. EAX = DX:AX
        ; rebuilt on the stack; the digits are pushed as 32-bit words
        ; and popped with POP EAX. The output and the digit order are
        ; identical to the pair version for every 32-bit value (the
        ; quotient always fits EAX, so no #DE is possible).
        push dx,ax
        pop eax                        ; EAX = DX:AX
        mov ebx,10
        xor ecx,ecx
@@l3:   xor edx,edx
        div ebx                        ; EAX = quotient, EDX = digit (0..9)
        push edx
        inc cx
        test eax,eax
        jnz @@l3
@@o3:   pop eax
        add al,'0'
        stosb
        loop @@o3
        ret
        else
        mov si,10
        xor cx,cx
@@l:    push ax
        mov ax,dx
        xor dx,dx
        div si
        mov bx,ax
        pop ax
        div si
        push dx
        mov dx,bx
        or bx,ax                       ; fix 172: test the 32-bit quotient
        jz @@e                         ; WITHOUT destroying DX:AX - BX holds
        inc cx                         ; the high quotient and is dead here.
        jmp @@l                        ; 2.00's "or dx,ax" left DX = high|low
                                        ; and the next iteration divided the
                                        ; mangled pair: the value never hit
                                        ; 0:0, the loop pushed one word per
                                        ; round until SP walked through the
                                        ; whole segment and the program
                                        ; itself - 'I' and 'V' hung the
                                        ; viewer (the reported cuelgue)
@@e:    inc cx
@@o:    pop ax
        add al,'0'
        stosb
        loop @@o
        ret
        endif
U2A32 endp

ShowInfo proc uses ax bx cx dx di si es
        push ds
        pop es
        ; 2.02g (fix 234): the hand-written push/pop block (7 registers,
        ; popped in reverse at the single exit) is the proc uses form -
        ; identical bytes, no save/restore pair to keep in sync.
        ; Build the info lines into infoBuf (7 slots of 80 bytes each).
        ; PopLine clips to the popup width, so overflow is safe.
        ; Line 1: "File: <name>"
        mov di,offset infoBuf
        mov si,offset sIFile
        call Cpy
        SRCNAME si
        call Cpy                        ; 3.64: Cpy parked DI on the NUL -
                                        ; the store after it was dead
        ; Line 2: "Size: <bytes> bytes"
        mov di,offset infoBuf+80
        mov si,offset sSize
        call Cpy
        GET32 fileSize,ax,dx
        call U2A32
        mov si,offset sBytes
        call Cpy                        ; 3.64: ditto - sBytes carries its
                                        ; own NUL
        ; Line 3: "Date: <dd-mm-yyyy hh:mm>" (file date/time, INT 21h 5700h)
        mov di,offset infoBuf+160
        .if (isFile)
                mov bx,hFile
                mov ax,5700h
                int 21h
                .if (!carry?)
                        mov bx,dx              ; 3.16 FIX: BX = the DATE (DX);
                                                ; 3.14 parked CX here - CX is the
                                                ; TIME, so the day/month/year
                                                ; extractions below printed bits of
                                                ; the time and the hour/minute block
                                                ; printed bits of the date. BX
                                                ; survives Cpy/U2A (uses, 276).
                        mov si,offset sIDate
                        call Cpy
                        mov ax,bx
                        and ax,1Fh            ; day of month
                        call U2A2             ; 3.14: two digits
                        mov al,'-'
                        stosb
                        mov ax,bx
                        shr ax,5              ; month (SMART.INC: faster than mov cl,5)
                        and ax,0Fh
                        call U2A2
                        mov al,'-'
                        stosb
                        mov ax,bx
                        shr ax,9              ; year - 1980 (SMART.INC macro)
                        add ax,1980
                        call U2A
                        mov al,' '
                        stosb
                        mov bx,cx              ; 3.16 FIX: BX = the TIME (CX);
                                                ; survives Cpy/U2A (uses, 276)
                        mov ax,bx
                        shr ax,11             ; hour (SMART.INC macro)
                        call U2A2
                        mov al,':'
                        stosb
                        mov ax,bx
                        shr ax,5              ; minute
                        and ax,3Fh
                        call U2A2
                .endif
        .endif
        mov byte ptr [di],0
        ; Line 4: "Lines: <totLines>" - 2.10 (251): U2A32, the 16-bit
        ; U2A truncated counts past 65.535
        mov di,offset infoBuf+240
        mov si,offset sILines
        call Cpy
        .if (isFile && !eofSeen)        ; 3.02c: unknown → "?"
                mov al,'?'
                stosb
        .else
                GET32 totLines,ax,dx
                call U2A32
        .endif
        mov byte ptr [di],0
        ; Line 5: "Position: line <curLine+1>" - the pair add (251)
        mov di,offset infoBuf+320
        mov si,offset sIPos
        call Cpy
        GET32 curLine,ax,dx
        add ax,1
        adc dx,0
        call U2A32
        mov byte ptr [di],0
        ; Line 6: blank
        mov byte ptr infoBuf+400,0
        ; Line 7: mode
        mov di,offset infoBuf+480
        .if (hexMode)
                mov si,offset sIHex
        .else
                mov si,offset sIText
        .endif
        call Cpy                        ; 3.64: the mode string carries its
                                        ; own NUL - the store was dead
        ; Show the popup (7 lines, width 44)
        mov bx,offset infoTab
        mov cx,7
        mov dx,44
        call PopUp
        ret
ShowInfo endp

PrintFile proc uses ax bx cx dx         ; 3.16: SI/DI/ES dropped - the body
        .if (!isFile)                   ; never touches them (PopUp, the only
                ret                     ; ES user here, balances its own
        .endif                          ; save/restore)
        SAVEPOS prnSave               ; fix 178: saved before anything can
        mov dx,offset sPRN            ; fail, restored on every exit - the
        mov ax,3D01h                  ; 2.00 error paths returned with the
        int 21h                       ; reader anchored at BOF while curPos
        jc @@err                      ; still pointed at the view, so the
        mov word ptr prnH,ax          ; next refill served the file's top
        mov bx,hFile
        xor cx,cx
        xor dx,dx
        mov ax,4200h
        int 21h
        CLR32 bBase
        mov bLen,0
        mov bIdx,0
        mov hFull,0
@@l:    mov bx,hFile
        mov ah,3Fh
        mov dx,offset bBuf
        mov cx,BUFSZ
        int 21h
        jc @@err2
        test ax,ax
        jz @@eof
        mov cx,ax
        mov bx,word ptr prnH
        mov ah,40h
        mov dx,offset bBuf
        int 21h
        jc @@err2
        jmp @@l
@@eof:  mov bx,word ptr prnH
        mov ah,40h
        mov dx,offset sFF
        mov cx,1
        int 21h
        mov bx,word ptr prnH
        mov ah,3Eh
        int 21h
        DROPBUF                       ; 3.14: the DOS pointer sits at EOF
        RESTPOS prnSave
        call SeekSoft
        ret
@@err2: mov bx,word ptr prnH
        mov ah,3Eh
        int 21h
        DROPBUF                       ; 3.14: same, after a failed read/write
@@err:  RESTPOS prnSave               ; fix 178
        call SeekSoft
        mov bx,offset errTab
        mov cx,3
        mov dx,30
        call PopUp
        ret                           ; 2.02g (fix 234): the uses epilogue
PrintFile endp                        ; replaces the pop es..pop ax block

DoSearch proc uses bx cx dx si di bp
        .if (!isFile || !srValid || hexMode) ; 3.42: hex mode answers AL=0 -
                xor al,al               ; a match's TEXT line number would
                ret                     ; repaint an unrelated HEX row (the
        .endif                          ; F3/F9 handlers call this directly)
        mov scanning,1                  ; 3.24: the scan keeps its read
        SAVEPOS srSave
        GET32 curLine,ax,dx
        .if (srBack)
                test ax,ax                ; the 32-bit zero test (243):
                jnz @@sb1               ; on line 0: nothing above
                test dx,dx
                jz @@nf
@@sb1:          xor ax,ax               ; fix 174: back scans from BOF and
                xor dx,dx               ; keeps the LAST match < curLine
        .else
                add ax,1                ; start = curLine+1, the pair add
                adc dx,0                ; (2.10/243: the 16-bit inc wrapped
                                        ; near line 65535)
                .if (eofSeen)           ; 3.00 (273): only a FINAL total
                                        ; may rule "not found" unread -
                                        ; with a discovered-so-far count
                                        ; the scan must walk past the
                                        ; frontier (the early exit sent
                                        ; every past-frontier search to
                                        ; @@nf without reading a line)
                cmp dx,word ptr totLines+2      ; >= totLines: not found
                ja @@nf            ; 2.02b fix: UNSIGNED (was .if SIGNED -
                jb @@sf1           ; files >= 32768 lines read totLines as
                cmp ax,word ptr totLines   ; negative, so the forward search
                jae @@nf                   ; from any early line silently
        @@sf1:                     ; reported "not found" without scanning
        .endif                     ; a single line)
        .endif
        ; 3.09: NO MORE WALK FROM BOF. 3.08 re-read the file from byte 0 up
        ; to curLine+1 before every forward scan and AGAIN from byte 0 (GoLine)
        ; to land on the hit: a repeated F3 deep in a big file paid two
        ; whole-file passes per press. The reader already sits on the start of
        ; curLine (srSave), so a forward scan just steps over that line and
        ; goes on; every line's start is noted BEFORE its RdLine (srTmp) and a
        ; hit keeps it (srPos), so the view lands on the hit with no second
        ; pass. Back scans still start at BOF (they keep the LAST hit below
        ; the view) but share the srPos landing. The scroll ring is emptied
        ; only on a hit (cCnt=0: Up rebuilds it with its exact rescan), so a
        ; failed or aborted search no longer clobbers it. FIX 174/190/250's
        ; absolute counter DI:BP is unchanged: it numbers the first line read.
        mov di,ax                     ; DI:BP = the absolute line counter,
        mov bp,dx                     ; captured BEFORE SeekSoft clobbers AX/DX
        .if (srBack)
                CLR32 curPos             ; back: from BOF
        .else
                ; 3.18 FIX (the "search loses the window" report): curPos
                ; is the READER's position, NOT the view's top line. It
                ; sits one page BELOW the top after LoadFirst and after
                ; every Down (it is the next uncounted line there). The
                ; old scan trusted it: it started linesVis lines below
                ; the view, missed every match on screen (text visible in
                ; the window came back "not found" when it had no later
                ; copy) and numbered the hit curLine+1+n - the status
                ; then disagreed with the view by a full page and the
                ; next Up/Down/PgDn rebuilt the view from the wrong base.
                ; vPos[curLine mod VPOSN] is the top line's true start:
                ; every painter (LoadFirst, DrwCnt's cold fill, DrwUp1,
                ; DrwDn1) stores row 0 of the view there. (Hex never gets
                ; here: the entry gate answers AL=0 first - the 3.58
                ; round deleted the dead ".if (!hexMode)" wrapper that
                ; 3.42 left guarding this block.)
                mov bx,word ptr curLine
                mov ax,bx
                mov dx,word ptr curLine+2
                and bx,VPOSN-1
                shl bx,2                ; BX = (curLine mod 64)*4
                cmp word ptr vTag[bx],ax        ; 3.20: VALIDATE -
                jne @@srwlk     ; a walk-aliased slot would start
                cmp word ptr vTag[bx+2],dx      ; the scan at a
                jne @@srwlk     ; FOREIGN line (misses + miscounts)
                POS2CUR vPos,bx,dx      ; 3.64: the fold (3.53's dword
                                        ; top fetch)
                jmp @@srok
@@srwlk:        ; 3.20: stale: GoLine re-derives the top exactly
                GET32 curLine,cx,si
                call GoLine
@@srok:
        .endif
        call SeekSoft                 ; anchor the reader at curPos
        .if (!srBack)
                mov cntMode,1         ; forward: step over the top line
                call RdLine           ; (consume-only; EOF falls out below)
                mov cntMode,0
        .endif
        mov wDest,offset lBuf           ; 3.75: covers the WHOLE proc - nothing
                                        ; between here and the exits writes it
                                        ; (RdLine only reads it, MatchStr/
                                        ; KeyAvail/EatEsc/SeekSoft/ShowProg
                                        ; never touch it, and every later
                                        ; RdLine caller re-sets it), so the
                                        ; old re-stores at @@done and @@abort
                                        ; were dead (6 bytes, both builds)
        SET32 srLine,0FFFFh,0FFFFh       ; the match line waits in MEMORY (250)
@@l:    test di,0Fh                     ; 3.14: poll the key ring every 16th
        jnz @@cont                      ; line only (WalkMax's cadence) - it
        KeyAvail                        ; cost a segment load + 3 reads/line
        jz @@cont
        cmp ax,011Bh                    ; 3.04: the peek is KeyAvail's
        jne @@drain                     ; return (AX = key, BX = head) and
        EatEsc                          ; BOTH keys drain through EatEsc -
        jmp @@abort                     ; the abort ESC no longer leaks
@@drain:                                ; into Main's poll (it would quit)
        EatEsc
@@cont: CPY32 srTmp,curPos               ; 3.09: this line's start, noted
                                         ; before the read advances curPos
        mov bx,di                       ; 3.20 FIX: the slot index is DI
        and bx,VPOSN-1                  ; mod 64 (the pair's LOW word;
        shl bx,2                        ; 3.19 indexed BP, the high).
        VPSTORE bx                      ; 3.19: vPos: line DI:BP's start
        mov word ptr vTag[bx],di        ; 3.20: the tag = the exact line
        mov word ptr vTag[bx+2],bp
        call RdLine
        .if (!al)
                jmp @@done
        .endif
        mov si,offset lBuf
        mov cx,srLen
        call MatchStr
        .if (al)
                SET32 srLine,di,bp       ; remember the match (250)
                                         ; - the 32-bit pair
                CPY32 srPos,srTmp               ; 3.09: and where it starts
                .if (!srBack)
                        jmp @@done      ; forward: the scan ends there;
                .endif                  ; back: keep the LAST match below
        .endif                          ; the view (fix 174)
        add di,1                        ; the counter pair advances (250)
        adc bp,0
        .if (srBack)                  ; fix 174: the back scan stops at the
                cmp bp,word ptr curLine+2  ; view's line (unsigned pair compare)
                ja @@done
                jb @@sk1
                cmp di,word ptr curLine
                jae @@done
        @@sk1:
        .endif
        jmp @@l
@@done: cmp word ptr srLine,0FFFFh      ; the 32-bit sentinel test (250)
        jne @@found
        cmp word ptr srLine+2,0FFFFh
        je @@nf
@@found:
        CPY32 curLine,srLine            ; curLine = the match (243/252)
        CPY32 curPos,srPos              ; 3.09: the reader goes to the hit's
        mov cCnt,0                      ; start - no GoLine walk; ring empty
        mov vcValid,0
        call SeekSoft                   ; hard seek or in-block, as needed
        call ShowProg                   ; 3.21: the bar reads the HIT's
                                        ; position (the scan's last refill
                                        ; can sit a block past it) - still
                                        ; scanning: the READ gauge, exactly
                                        ; the 3.21 meaning
        mov scanning,0                  ; 3.24: view gauge from here on
        mov al,1
        ret
@@abort:RESTPOS srSave                ; fix 175: re-anchor on the old view
        call SeekSoft
        call ShowProg                 ; 3.21: the scan's FillBuf left the
        xor al,al                     ; 20-cell bar mid-walk - repaint it
        mov scanning,0                  ; 3.24: clear after the repaint
        ret                           ; at the restored position
@@nf:   RESTPOS srSave
        call SeekSoft
        call ShowProg                 ; 3.21: the not-found walk's LAST bar
        mov scanning,0                  ; 3.24: clear after the repaint
        mov bx,offset nfTab           ; state stayed on the status row
        mov cx,3                      ; after the restore (the "bar stuck
        mov dx,28                     ; at 100" report): repaint it - the
        call PopUp                    ; text row is untouched by the scan
        xor al,al
        ret                           ; 2.02g (fix 234): the uses epilogue
DoSearch endp                          ; replaces the pop bp..pop bx block

MatchStr proc uses bx cx dx si di
        ; 3.09: first-character scan + verify. The 3.08 version restarted a
        ; full compare at EVERY text position (reloading the pattern char,
        ; folding BOTH chars, rewinding SI/DI): ~2x the cost of the line
        ; scanner itself on an 8086. Now the pattern is pre-folded (AskSrch),
        ; the scan loops fold only the text char and compare it with the first
        ; pattern char; a hit verifies the rest from the position after it.
        ; Same contract: SI = ASCIZ line, CX = srLen > 0, AL=1 found.
        .if (cx == 0)
                xor al,al
                ret
        .endif
        mov dl,byte ptr srPat           ; first pattern char (folded if caseless)
        mov dh,srCase
        test dh,dh
        jnz @@scanS
@@scanI:lodsb                           ; caseless: fold the text char only
        cmp al,'a'
        jb @@i1
        cmp al,'z'
        ja @@i1
        sub al,20h
@@i1:   cmp al,dl
        je @@cand
        test al,al
        jnz @@scanI
        jmp @@nofound
@@scanS:lodsb                           ; case-sensitive: plain compare
        cmp al,dl
        je @@cand
        test al,al
        jnz @@scanS
@@nofound:
        xor al,al
        ret
@@cand: mov ch,cl                       ; CL = length (<= 31), CH = counter
        dec ch                          ; chars still to verify
        jz @@hit                        ; one-char pattern
        mov bx,si                       ; resume point after a failed verify
        mov di,offset srPat+1
@@vf:   lodsb
        test dh,dh
        jnz @@v1
        cmp al,'a'
        jb @@v1
        cmp al,'z'
        ja @@v1
        sub al,20h
@@v1:   cmp al,[di]
        jne @@vfail
        inc di
        dec ch
        jnz @@vf
@@hit:  mov al,1
        ret
@@vfail:mov si,bx
        test dh,dh
        jz @@scanI
        jmp @@scanS
MatchStr endp                           ; replaces the pop di..pop bx block

; (UpCase was folded into MatchStr's inner loop by fix 230: it had no
; other caller, and the CALL/RET pair it cost per compared character
; dominated the insensitive search scan.)

SetBm proc
        CPY32 bmLine,curLine            ; 2.10 (243): the 32-bit bookmark
        mov ax,hPos
        mov bmHPos,ax
        mov bmValid,1
        ret
SetBm endp

GotoBm proc
        xor al,al               ; 3.00 (263): the proc RETURNS the
                                ; repaint flag - AL=0 unless it
                                ; really repositioned below
        .if (!bmValid)
                ret
        .endif
        CPY32 curLine,bmLine            ; 2.10 (243): the 32-bit pair
        mov ax,bmHPos
        mov hPos,ax
        mov vcValid,0
        .if (hexMode)           ; fix 177: hex rows address directly -
                mov al,1             ; HexDraw seeks per row, no text walk
                                     ; (3.00: the old xor al,al/ret left
                                     ; curLine moved but AL=0 - the 2.14
                                     ; caller's mov al,1 papered over it;
                                     ; with the flag returned it must
                                     ; report the move it made)
        .else
                GET32 curLine,cx,si     ; 3.31: the walk count pair is
                call GoLine             ; explicit now
                mov al,1
        .endif
        ret
GotoBm endp

;------------------------------------------------------------------------------
; DetectBinary - the binary probe (fix 179): count the bytes of the
; first 512 outside 9..13/32..126; >= 20% of them (FastIMul 20) set
; binFile and the boot enters hex mode. 3.59: the scan runs IN PLACE on
; bBuf. Boot contract: this proc is the file's FIRST reader - the state
; block is zeroed, so bLen/bIdx/hFull are 0 and one FillBuf primes the
; block (the old loop paid one GetByte call per byte, ~40 cycles/byte
; on an 8086 per HexRow's fix-227 measure, and copied to hxBuf first).
; The classify windows ride LODSB exactly as before (0..8 and 14..31
; control, 9..13 TAB/LF/VT/FF/CR, 32..126 printable, 7Fh..FFh count as
; binary); the verdict math and the 3.10 probe isolation are untouched.
; 3.60: the loop tail took the USE386 split - DEC/JNZ on the 386, LOOP
; on the 8086 (the fix-134 idiom pair, see the header).
; The reader state left behind is byte-identical to the old reset: the
; scan never moved bIdx, so the re-arm below only re-states it and
; LoadFirst's SeekSoft stays the no-op in-block rewind (or, for a short
; file, no DOS call at all - the old path had already consumed the
; block and re-seeked). USES dropped: the one caller (Init) holds no
; registers across the call, and ES never left DS here.
;------------------------------------------------------------------------------
DetectBinary proc
        .if (!isFile)
                ret
        .endif
        .if (!bLen)
                call FillBuf            ; the probe's (and the boot's) one
        .endif                          ; read: the block lands in bBuf
        mov cx,bLen                     ; classify min(512, bLen) bytes
        cmp cx,512
        jbe @@dn                        ; short file: scan what arrived
        mov cx,512
@@dn:   jcxz @@rst                      ; empty file: no verdict (0*20 >= 0
        mov di,cx                       ; would flip it to hex - the old
        mov si,offset bBuf              ; block answered @@rst first)
        xor dx,dx
@@cl:   lodsb
        cmp al,9
        jb @@bin                   ; 0..8: control
        cmp al,13
        jbe @@ok                   ; 9..13: TAB/LF/VT/FF/CR
        cmp al,20h
        jb @@bin                   ; 14..31: control
        cmp al,7Eh
        jbe @@ok                   ; 32..126: printable
@@bin:  inc dx                     ; >= 7Fh counts (fix 179)
@@ok:   if USE386
        dec cx                     ; fix 134's form: DEC/JNZ, 9 cycles
        jnz @@cl                   ; taken on a 386 against LOOP's 13
        else                       ; (the 8086 swap: LOOP 17 beats
        loop @@cl                  ; DEC/JNZ 19). Flags are dead at
        endif                      ; the exit - FastIMul/cmp rebuild
        FastIMul ax,dx,20
        cmp ax,di
        jb @@rst
        mov binFile,1
@@rst:  mov bIdx,0                ; the scan never moved these: re-state
        mov hFull,0               ; the reset contract LoadFirst rides
        CLR32 curPos
        ret
DetectBinary endp

;------------------------------------------------------------------------------
; HexDraw - paint the hex view's linesVis rows. 3.44: the per-row body
; moved to HexRow (below) because DrwUp1/DrwDn1's hex branch now paints
; ONE row after sliding the other 22 in video RAM - the hex twin of the
; text slide: before 3.44 a single Down/Up in hex mode repainted all 23
; rows (23 address fields + 23x48 hex cells + 23x16 ASCII cells, each with
; its SeekSoft and copy) where the text path paid one row. HexDraw is now
; the ES=vSeg setup plus the 0..linesVis-1 loop. 3.71: the only caller
; (Draw) keeps no registers across the call, so the old AX BX CX DX SI DI
; uses save is gone (six dead push/pop pairs per repaint); BP is the loop
; counter and stays saved. ES is still left at vSeg - nothing relied on
; ES across the call.
;------------------------------------------------------------------------------
HexDraw proc uses bp                 ; 3.71: AX BX CX DX SI DI dropped -
                                     ; the body only uses BP (the loop
                                     ; counter HexRow preserves): six
                                     ; dead push/pop pairs less per full
                                     ; hex repaint. Draw (the only
                                     ; caller) keeps no registers across
                                     ; the call; BP stays saved for the
                                     ; Draw chain's BP discipline
        mov es,vSeg
        xor bp,bp
@@row:  call HexRow
        inc bp
        cmp bp,linesVis
        jb @@row
        ret
HexDraw endp

;------------------------------------------------------------------------------
; HexRow - paint ONE hex row. 3.44: HexDraw's per-row body verbatim (the
; 2.02 history below still applies to it). BP = the row index
; 0..linesVis-1 (the video row is bp+1) and is PRESERVED: HexDraw's loop
; counter and DrwUp1/DrwDn1's one-row paint live in it. ES must be vSeg on
; entry (HexDraw sets it once for the whole loop; the slide paths keep it
; across their REP). Clobbers AX BX CX DX SI DI. Flags dead.
; 2.02: complete rewrite. The 2.01 row had three defects visible in the
; screenshot: (a) the separate 23-row clear loop painted cols 1-77 but the
; per-row paint then wrote from col 1 again with stosw whose DI was
; recomputed from BP - rows past EOF were left as the clear's spaces but
; the address column of data rows showed "0000" because curPos was read
; AFTER GetByte had advanced bIdx through 16 bytes and the reader's curPos
; invariant (bBase+bIdx) had drifted from the row start stored in @@read;
; (b) no ASCII gutter was painted when the hex-byte loop's stosw count
; miscalculated the column budget; (c) DrwSt showed text-line numbers
; (meaningless in hex mode). The body paints one row: compute offset,
; blank the row if past EOF, else seek+read+paint in one pass. The address
; is captured BEFORE GetByte touches the reader.
;------------------------------------------------------------------------------
HexRow proc
        push bp
        ; byte offset = (curLine + bp) * 16 = (curLine+bp) << 4
        if USE386
        ; OPT: 386 native 32-bit ops - one shl eax,4 replaces 4 shl/rcl
        ; pairs (~40 cycles saved per row, ~920 per hex frame). 2.10
        ; (243): the movzx of the WORD curLine is gone - it truncated
        ; the high word; the full 32-bit row number rides eax directly
        mov     eax,dword ptr curLine
        movzx   edx,bp
        add     eax,edx               ; eax = curLine+bp (32-bit)
        shl     eax,4                 ; eax = (curLine+bp) * 16
        cmp     eax,dword ptr fileSize
        jae     @@blank               ; past EOF
        mov     dword ptr curPos,eax  ; capture BEFORE GetByte moves reader
        else
        mov     ax,word ptr curLine
        mov     dx,word ptr curLine+2 ; 2.10 (243): the high word is LOADED,
        add     ax,bp                 ; not synthesized - the 2.02b
        adc     dx,0                  ; "mov dx,0 / adc dx,0" carry dance
        shl     ax,1             ; x2   retired with the 16-bit curLine
        rcl     dx,1
        shl     ax,1             ; x4
        rcl     dx,1
        shl     ax,1             ; x8
        rcl     dx,1
        shl     ax,1             ; x16
        rcl     dx,1
        ; past EOF? -> blank row
        cmp     dx,word ptr fileSize+2
        ja      @@blank
        jb      @@read
        cmp     ax,word ptr fileSize
        jae     @@blank
@@read: ; capture the row's byte offset BEFORE GetByte moves the reader
        mov     word ptr curPos,ax
        mov     word ptr curPos+2,dx
        endif
        call SeekSoft
        ; 2.02f (fix 227) OPT: when the whole row lies inside the
        ; buffered block, copy the 16 bytes STRAIGHT from bBuf - 16
        ; GetByte calls (call+ret plus the bIdx/bLen tests each,
        ; ~40 cycles per byte on an 8086) become one REP MOVS
        ; (~9 cycles per byte on an 8086, ~1 on a 386: ~480 cycles
        ; less per hex row on an 8086, ~11K per 23-row frame). The
        ; reader state is identical (bIdx += 16, hFull = 0: SeekSoft
        ; just cleared it) and the GetByte path below still handles
        ; the block edge, the refill and the EOF padding.
        mov     ax,bLen
        sub     ax,bIdx                 ; bytes left in the block
        cmp     ax,16
        jb      @@rl                    ; short: the GetByte path
        push    es,ds
        pop     es                      ; ES=DS: bBuf -> hxBuf copy
        mov     si,bIdx
        add     si,offset bBuf
        mov     di,offset hxBuf
        mov     cx,16
        BLKCP                           ; widest copy of the build (even)
        pop     es
        add     bIdx,16                 ; same invariant GetByte leaves
        jmp     @@paint
@@rl:   mov di,offset hxBuf
@@rl1:  call GetByte            ; 3.04: FillBuf saves nothing - GetByte's
        jc @@pad                ; refill clobbers CX, so both loops count
        mov [di],al             ; with DI against the slot end
        inc di
        cmp di,offset hxBuf+16
        jb @@rl1
        jmp @@paint
@@pad:  xor al,al
@@padl: mov [di],al
        inc di
        cmp di,offset hxBuf+16
        jb @@padl
@@paint:
        ; 3.23: video offset = (bp+1)*rowLen + 2 - one MUL per row, the
        ; old (bp<<7)+(bp<<5) chain assumed the fixed 160-byte stride
        mov ax,bp
        mul rowLen
        mov di,ax
        add di,rowLen
        ADD2 di
        ; address: 8 hex digits from the captured curPos (untouched by
        ; GetByte - it lives in memory, read here after the read loop)
        GET32 curPos,ax,dx
        mov cx,ax               ; park low word in CX (HexB preserves CX)
        mov ah,ATTR_CONT        ; attribute for the whole row
        mov al,dh
        call HexB               ; bits 24-31
        mov al,dl
        call HexB               ; bits 16-23
        mov al,ch
        call HexB               ; bits 8-15
        mov al,cl
        call HexB               ; bits 0-7
        ; separator: 2 spaces
        mov al,' '
        stosw
        stosw
        ; 16 hex bytes, each "XX " (2 hex digits + 1 space)
        mov si,offset hxBuf
        mov cx,16
@@bl:   lodsb
        call HexB
        mov al,' '
        stosw
        if USE386
        dec cx
        jnz @@bl
        else
        loop @@bl
        endif
        ; ASCII gutter: 16 chars, unprintables -> '.'
        mov si,offset hxBuf
        mov cx,16
@@al:   lodsb
        cmp al,20h
        jb @@ad
        cmp al,7Eh
        jbe @@ap
@@ad:   mov al,'.'
@@ap:   stosw
        if USE386
        dec cx
        jnz @@al
        else
        loop @@al
        endif
        mov ax,A_CONT or ' '    ; 3.23: tail cells = visCols-74 (the hex
        mov cx,visCols          ; line paints 8+2+48+16 = 74 cells; 3 on
        sub cx,74               ; an 80-column screen)
        rep stosw
        jmp @@next
@@blank:
        ; past EOF: clear this row's content cells to spaces
        mov ax,bp
        mul rowLen              ; 3.23: variable stride
        mov di,ax
        add di,rowLen
        ADD2 di
        mov ax,A_CONT or ' '
        mov cx,visCols
        rep stosw
@@next: pop bp
        ret
HexRow endp

;------------------------------------------------------------------------------
; HexB - paint AL as two hex digits at ES:DI (AH = attribute). fix 187:
; this was HexDraw's LOCAL "@@hexb" subroutine, but a "proc uses" body
; gets EVERY "ret" expanded with the register pops (ASMC/MASM USES
; semantics) - the local ret became 7 pops + ret and each of the 36
; calls per row ate 7 words of CALLER stack: HexDraw returned through
; a garbage address into the PSP, walked the zeros straight into the
; entry point and RE-RAN Init - Alt+H and every binary file's auto
; hex view crashed the viewer. As its own proc (no USES) its ret is a
; plain ret again.
;------------------------------------------------------------------------------
HexB proc
        mov bl,al
        shr al,4                 ; SMART.INC: native on 386, 4 shifts on 8086
        add al,'0'
        cmp al,'9'
        jbe @@h1
        add al,7
@@h1:   stosw
        mov al,bl
        and al,0Fh
        add al,'0'
        cmp al,'9'
        jbe @@h2
        add al,7
@@h2:   stosw
        ret
HexB endp


;------------------------------------------------------------------------------
; Data - inside the code segment so "-bin"/COM output is self-contained.
; zStart..zEnd is cleared by Init with a single REP STOSB.
; FIX 97 moved the bulk buffers to the END as dup(?) behind the
; FILEEND marker, cut right after by a build script (41.174 ->
; 5.941 bytes in 1.14); FIX 115 retires the cut: the buffers are
; now offset equates (see the tail) and the assembler emits the
; final image in one step. A write-before-read
; audit per buffer backs the change: fName is written by ParseCmd
; before any read (and never read when isFile=0), lBuf's [0] and
; length byte are written by RdLine's entry/exit before any paint,
; stBuf by StatLoad/DrwSt before PaintStat, bBuf by FillBuf before any
; scan (bLen gates it), cache by CachePos before the cCnt-guarded
; reads, svScr by Init's save before Done's restore, popSave by the
; PopUp save loop before the restore loop, vPos by the VPSTORE fills
; before the guarded hot reads, tBuf by Truename before the SCASB.
; The ONE exception is vCache: short files read the EOF rows, STDIN
; reads slots below the first fill and ring slots beyond a short pipe
; - they must paint as blank, so Init clears it once with BLKFIL
; (fix 97).
;------------------------------------------------------------------------------
; 3.00 (271): the block is reordered dwords/words/bytes so every
; 32-bit pair sits on an even offset with no padding wasted - the
; REP STOSB clear above is untouched, only the layout changed.
ZPAD0           label byte              ; 3.14/3.15: even-align the state block
ZPN = (offset ZPAD0 - offset ORGSTART) AND 1    ; (the 272 idiom: no ALIGN -
ZPAD            db ZPN dup(0)           ; illegal in .model tiny, no $ in IF);
                                        ; the code above changes size with
                                        ; every edit and zStart's parity
                                        ; followed it - dwords and words
                                        ; stay word-aligned for any size
zStart          label byte
curPos          dd 0
rdHi            dd 0                    ; 3.27: the LOADED frontier - the
                                        ; high-water mark of what a DOS
                                        ; read has ever reached (FillBuf
                                        ; updates it). The gauge is the
                                        ; LOAD progress now: it never
                                        ; regresses when the view seeks
                                        ; backward, and a read that hit
                                        ; EOF leaves it at fileSize, so
                                        ; a counted/loaded file stays at
                                        ; 100% while you scroll
savPos          dd 0
tmpPos          dd 0
backAmt         dd 0
scMark          dd 0                    ; 3.49: ScrUp's stall watchdog
                                        ; checkpoint (curPos at the scan
                                        ; start, compared every 8192 lines;
                                        ; zero progress = the 3.12 class)
curLine         dd 0                    ; 2.10 (243): 32-bit - the
                                        ; 65.535-line limit is gone
totLines        dd 0                    ; 2.10 (243): 32-bit. 3.00: the
                                        ; highest line PROVEN so far -
                                        ; it only grows on demand, and
                                        ; eofSeen makes it final
bBase           dd 0
vcTop           dd 0                    ; view cache: top line number (63;
                                        ; 2.10 (243): 32-bit like curLine)
bmLine          dd 0                    ; 2.10 (243): 32-bit bookmark line
srLine          dd 0                    ; 2.10 (250): DoSearch's match
                                        ; line - 32-bit, lives beside the
                                        ; other search state
srPos           dd 0                    ; 3.09: start of the hit line (DoSearch)
srTmp           dd 0                    ; 3.09: start of the line being read
fileSize        dd 0
cfPos           dd 0                    ; 3.07: the frontier byte offset (the
                                        ; start of the next uncounted line,
                                        ; materialized by @@cabort = curPos)
cfLines         dd 0                    ; 3.07: the line count PROVEN at cfPos
                                        ; (DI:BP at the abort). CountFull starts
                                        ; DI:BP = cfLines so the running total
                                        ; is absolute, not relative to cfPos
srSave          dd 0                    ; 3.16: DoSearch's curPos save (175) -
                                        ; write-before-read (SAVEPOS at entry),
                                        ; moved here from the data tail so the
                                        ; image stops carrying run-time scratch
prnSave         dd 0                    ; 3.16: PrintFile's curPos save (178) -
                                        ; write-before-read (SAVEPOS at entry)
hFile           dw 0
cCnt            dw 0
cHead           dw 0                    ; scroll ring: next write slot,
                                        ; most recent entry is cHead-1
                                        ; (fix 100; lives inside the Init-
                                        ; cleared block, like cCnt)
bLen            dw 0
bIdx            dw 0
hPos            dw 0                    ; horizontal window start (fix 47)
rIdx            dw 0                    ; next STDIN ring slot (fixes 50/85)
ringN           dw 0                    ; ring slots: LINES_VIS file (3.17) /
                                        ; RingInit's STDIN size - 64 (the
                                        ; near fallback) up to 2048 (the far
                                        ; ring, 3.76); "23/46" were the 2.x
                                        ; ring the comments kept mentioning
ringSeg         dw 0                    ; 3.76: the ring's segment (RingInit,
                                        ; STDIN only): DS+((vCache+15)/16)
                                        ; (the near fallback, rounded at
                                        ; runtime - 3.76b) or DS+1000h (the
                                        ; far ring past the first 64 KiB).
                                        ; 0 in file mode: RingPaint branches
                                        ; on it, file mode keeps the SLOTPTR
                                        ; walk; a slot lives at ringSeg +
                                        ; slot*16, offset 0 (slot*256 bytes
                                        ; is always paragraph aligned)
ringMsk         dw 0                    ; 3.76: rIdx's wrap mask (ringN-1;
                                        ; both ring sizes are powers of two,
                                        ; the 3.64 branchless wrap survives
                                        ; with a variable mask)
popRow          dw 0
popCol          dw 0
popLines        dw 0
popOff          dw 0            ; pop-up corner offset, reused 3x (fix 33)
bmHPos          dw 0
srLen           dw 0
prnH            dw 0                    ; 3.16: PrintFile's PRN handle - written
                                        ; before every read (the error paths
                                        ; run after the open sets it)
askMax          dw 0                    ; 3.16: PopAsk's per-call state - all
askBuf          dw 0                    ; three are written at PopAsk's entry
askCnt          dw 0                    ; before any read (moved from the data
                                        ; tail: the image carries no scratch)
mPres           db 0
hFull           db 0
hByte           db 0
keyScan         db 0
moved           db 0
repCnt          db 0                    ; 3.43: repeats drained per burst
                                        ; - the paint must cover N moves;
                                        ; zeroed at the paint decision
dragRow         db 0                    ; 3.43: the thumb row the drag
                                        ; wait is parked on (0-based,
                                        ; already clamped)
cntMode         db 0                    ; RdLine consume-only pass (49)
vSlot           db 0                    ; view cache: top row's slot (63)
vcValid         db 0                    ; slots hold lines vcTop..+22 (63)
; --- 2.00 new state (fix 182: the wrap/line-number/word-count plans
; and their 13 dead slots are gone - nothing ever read them) ---
hexMode         db 0
binFile         db 0
wrapOn          db 0                    ; 2.02: word wrap toggle ('W')
bmValid         db 0
srBack          db 0
srCase          db 0
srValid         db 0
eofSeen         db 0                    ; 3.00: a read proved the file's
                                        ; end - totLines is final
escHit          db 0                    ; 3.00: the walk was ESC-aborted
wNote           db 0                    ; 3.19: WalkMax notes vPos only
                                        ; when the walk numbers lines
                                        ; absolutely (a BOF start)
cfCR            db 0                    ; 3.04: CountFull's CR pending at a
                                        ; block edge - the next block's
                                        ; first byte decides CRLF or CR-only
cfValid         db 0                    ; 3.07: a saved count frontier exists
                                        ; (a prior End-CountFull was aborted
                                        ; mid-file). cfPos/cfLines hold the
                                        ; byte offset and the line count PROVEN
                                        ; up to that point, so the next End
                                        ; RESUMES the count from there instead
                                        ; of rescanning from BOF. Cleared on
                                        ; file open (LoadFirst) and when the
                                        ; count reaches EOF (the total is final,
                                        ; nothing to resume).
lfnAvail        db 0                    ; 3.00: AX=71A0h reported LFN
rowCnt          db 0                    ; 3.00: DrwCnt's proven-line count
scanning        db 0                    ; 3.24: a file walk is running
                                        ; (WalkMax/CountFull/DoSearch) -
                                        ; ShowProg paints the READ gauge
                                        ; while set, the VIEW gauge when
                                        ; the total is known, an empty rail
                                        ; at boot
barNum          dd 0                    ; 3.24: ShowProg's numerator /
barDen          dd 0                    ; denominator - DEDICATED scratches:
                                        ; FillBuf calls ShowProg INSIDE
                                        ; RdLine, and RdLine's callers (End's
                                        ; totLines save, ScrUp's @@scan
                                        ; limit) park live values in tmpPos
                                        ; across the call - borrowing tmpPos
                                        ; here clobbered them mid-walk.
                                        ; 3.25 FIX (the "gauge paints
                                        ; nothing between boot and End"):
                                        ; the 3.24 patch left barDen as a
                                        ; single dw and a stray third dw
                                        ; ate barCells - barDen's dword and
                                        ; barNum's OVERLAPPED, so barNum's
                                        ; low word always ended up as
                                        ; totLines' high word (0) and the
                                        ; view gauge painted 0 cells on
                                        ; every repaint. One dd each, no
                                        ; overlap, barCells separate.
stEvery         db 0                    ; 3.26: CountFull's status-throttle
                                        ; block counter (paint every 4th
                                        ; block = 128 KiB). The 3.00b
                                        ; barCells skip counter is gone:
                                        ; the full-row pad in PaintStat
                                        ; invalidated it (see ShowProg)
srPat           db 32 dup(0)
askTmp          db 32 dup(0)            ; 3.09: PopAsk's typing buffer for the search prompts
gtBuf           db 12 dup(0)            ; 3.09: the Goto prompt (10 digits + NUL)
zEnd            label byte
wDest           dw offset lBuf ; RdLine store target (63): pointer,
                                ; deliberately outside the Init-cleared
                                ; block (fix 63). 3.14: the words come
                                ; first, so wDest/vSeg stay even-aligned
                                ; whatever the byte count of the block above
hSpill          dw 0    ; 3.77: the spilled STDIN temp's write handle
                        ; while StdinSpill copies the pipe (closed as
                        ; soon as the copy ends; hFile then holds the
                        ; READ handle of the same path). 0 outside the
                        ; spill - Done's unlink gate reads it as a flag.
spillPend       db 0    ; 3.78: 1 = StdinSpillStart created the temp
                                ; and the copy is PENDING - the ring pick
                                ; armed the file geometry and Init's file
                                ; block must run StdinSpillCopy after the
                                ; chrome paints. Copy clears it when the
                                ; copy fails (the ring is rearmed there).
spillDel        db 0    ; 3.77: 1 = hFile names OUR OWN temp file and
                        ; must be DELETED at exit (StdinSpill created
                        ; it). 0 = a user file, keep it. Deliberately
                        ; outside zStart..zEnd: Init's REP STOSB clear
                        ; runs BEFORE StdinSpill in the same boot, but a
                        ; later spill flag would be wiped by any state
                        ; re-zero - the flag lives with hFile's own
                        ; lifetime instead, and ParseCmd's STDIN exit
                        ; leaves it 0 (the BSS image is zero at load).
vSeg            dw 0B800h       ; Init sets B000h for mono (mode 7)
svShape         dw 0
svCurs          dw 0
isFile          db 0            ; set by ParseCmd: NEVER zeroed by Init
svPage          db 0
svMode          db 0                    ; video mode at entry (fix 71)
svForced        db 0                    ; Init forced mode 3 (fix 71)
svBreak         db 0                    ; 3.38: the \^C flag at entry -
                                        ; checking goes off for the run
                                        ; (a Break during a walk would
                                        ; INT 23h-abort and skip Done's
                                        ; restores), Done sets it back
svSpare         db 0                    ; 3.38: pad - the byte block below
                                        ; stays even-counted, so every
                                        ; word var (rowLen, visCols...)
                                        ; keeps an even offset (see wDest)
scrRows         db 25                   ; actual text rows (BIOS 40h:84h+1)
scrCols         db 80                   ; 3.23: actual text columns (BIOS
                                        ; 40h:4Ah) - 80..132 supported, else
                                        ; 80; forced modes use 80
rowLen          dw 160                  ; 3.23: scrCols*2 - the row stride in
                                        ; bytes (every painter/scroll uses it)
visCols         dw 77                   ; 3.23: scrCols-3 - painted content
                                        ; columns between the borders
hWinMax         dw 177                  ; 3.23: LBUFCAP-visCols - the last
                                        ; useful horizontal window (named
                                        ; hWinMax: ASMC is case-blind and
                                        ; hPosMax would collide with the
                                        ; HPOSMAX equ; still < 256 so
                                        ; WrCntRow's low-byte compares of
                                        ; fix 66 stay valid)
linesVis        dw 23                   ; runtime content rows (1..LINES_VIS); set in Init
sSTDIN          db "STDIN",0
sTmpNam         db "4VIEW000.TMP",0    ; 3.77: the spill file's name
                                        ; template - the "000" is stamped
                                        ; with the INT 21h AH=2Ch hundredths
                                        ; each attempt (3 digits), so
                                        ; concurrent pipes rarely collide
                                        ; and a retry rolls to a new name;
                                        ; AH=3Ch (create/truncate) makes
                                        ; the collision harmless anyway -
                                        ; worst case two 4VIEWs share one
                                        ; spilled pipe. Plain 8.3, created
                                        ; in the CWD: no env scan, no
                                        ; AH=5Ah (not every DOS clone and
                                        ; not our test emulator serve it),
                                        ; and the file is unlinked at exit
                                        ; either way
sRoot           db "A:\",0              ; 3.00: the 71A0h probe root -
                                        ; Init rewrites the drive letter
if USE386
sHdr1           db "4VIEW386 ",'0'+VERMAJ,".",'0'+VMIN/10,'0'+VMIN mod 10," - ",0
else
sHdr1           db "4VIEW ",'0'+VERMAJ,".",'0'+VMIN/10,'0'+VMIN mod 10," - ",0
endif
sLoad           db "Loading ",0
sDots           db "...",0
sLn             db "Line ",0
sOff            db "Off ",0            ; 2.02: hex mode status prefix
sKey            db "   ",24,25,27,26," PgUp PgDn F1=Help F10=About ESC",0
sErr            db "Cannot open file.",13,10,'$'
if USE386
s386            db "This build requires a 386 or higher CPU.",13,10,'$'
endif
; help lines: printed by ShowHelp and drawn inside the F1 window (fix 21)
helpTab         dw a1,a2,a3,a4,a5,a6,a7,a8,a9,a10,a11,a12,a13,a14,a15,a16,a17,a18,a19,a20
if USE386
a1              db "4VIEW386 ",'0'+VERMAJ,".",'0'+VMIN/10,'0'+VMIN mod 10," - text viewer for DOS",0
else
a1              db "4VIEW ",'0'+VERMAJ,".",'0'+VMIN/10,'0'+VMIN mod 10," - text viewer for DOS",0
endif
a2              db "Copyright (c) 2025-2026 Javier G. Chamorro",0
a3              db 0
a4              db "Navigation:",0
a5              db "  Up/Dn         scroll one line",0
a6              db "  PgUp/PgDn     scroll one page",0
a7              db "  Home/End      top / bottom of file",0
a8              db "  Left/Right    shift the window",0
a9              db 0
a10            db "Search:",0
a11            db "  F / S         find / scan  (F3 again)",0
a12            db "  ` / ^         back-find    (F9 again)",0
a13            db "  ' / v         back-scan (case-sensitive)",0
a14            db "  G             goto line N",0
a15            db 0
a16            db "View:",0
a17            db "  Alt+H         hex view    I info popup",0
a18            db "  Ctrl+P print  W word-wrap  Ctrl+Y mark",0
if USE386
a19             db "F1 help  F10 about  ESC exit  4VIEW386",0
else
a19             db "F1 help  F10 about  ESC exit  4VIEW",0
endif
a20             db "Mouse: wheel/click scrolls the view",0
; about lines: drawn inside the F10 window (fix 29). @Date/@Time are
; stamped by ASMC at assembly time; the quotes are added around their
; expansion so the parser accepts the date slashes and time colons.
BUILD_DATE      catstr <">,@Date,<">
BUILD_TIME      catstr <">,@Time,<">
AV              = __ASMC__              ; real ASMC version (e.g. 240)
aboutTab        dw b1,b2,b3,b4,b5,b6,b7
if USE386
b1              db "4VIEW386 ",'0'+VERMAJ,".",'0'+VMIN/10,'0'+VMIN mod 10,0
else
b1              db "4VIEW ",'0'+VERMAJ,".",'0'+VMIN/10,'0'+VMIN mod 10,0
endif
b2              db "Copyright (c) 2025-2026",0
b3              db "Javier Gutierrez Chamorro (Guti)",0
b4              db "Built ",BUILD_DATE," ",BUILD_TIME,0
if USE386
b5              db "Target: 386+",0
else
b5              db "Target: 8088/8086",0
endif
b6              db "Assembler: ASMC ",'0'+AV/100,".",'0'+(AV mod 100)/10,'0'+AV mod 10,0
b7              db "Free to use, modify and distribute.",0
                db 0                    ; 3.42: the fix-81 idleCnt counter is
                                        ; retired (the hlt idle polls the mouse
                                        ; every pass). The pad byte stays
                                        ; OUTSIDE the cleared block and keeps
                                        ; the word block below even-aligned
                                        ; (3.14's layout note)
; --- 2.00 new data (3.16: askMax/askBuf/askCnt/srSave/prnSave/prnH moved
; into the Init-cleared state block above - all six are write-before-read) ---
nfTab           dw nf1,nf2,sBlank
errTab          dw err1,err2,sBlank
sBlank          db 0
sSize           db "Size: ",0
sBytes          db " bytes",0
sPRN            db "PRN",0
sFF             db 0Ch
nf1             db "*** Text not found ***",0
nf2             db 0
err1            db "Print error",0
err2            db 0
sAskFind        db "Find:",0
sAskScan        db "Scan:",0
sAskGoto        db "Go to line:",0
sAskFindB       db "Find back:",0
sAskScanB       db "Scan back:",0
; --- 2.02: info popup strings ---
sIFile          db "File: ",0
sILines         db "Lines: ",0
sIPos           db "Position: line ",0
sIDate          db "Date: ",0
sIHex           db "Mode: Hex view",0
sIText          db "Mode: Text view",0
infoTab         dw offset infoBuf, offset infoBuf+80, offset infoBuf+160, offset infoBuf+240, offset infoBuf+320, offset infoBuf+400, offset infoBuf+480
; --- fix 115 (over fix 97): the bulk tail is no longer DECLARED
; data. The ten work buffers are pure offset EQUates into the RAM DOS
; gives a COM beyond its image - exactly the byte offsets the 1.14
; dup(?) layout produced (same order, same sizes, no alignment
; games), so every code byte is unchanged; but the assembler now has
; NO item after the FILEEND stamp (except the 3.00 0/1-byte even pad
; below) and the assembler ends the emitted image at it:
; "ASMC -bin" alone gives the final ~6 KB COM, no truncation step (a
; plain -bin run used to pad 35.297 zero bytes up to the last dup(?)
; item - the reported 40K). The load footprint is the one fix 97
; audited: Init clears vCache (the only read-before-write buffer),
; every other buffer is written before it is read, and the stack
; lives ~7.6 KB above BMEMTOP at the top of the segment (24 KB until
; fix 118 doubled BUFSZ).
FILEEND         db "<4VIEW376>",0       ; last initialized bytes: the
                                        ; image stamp (fix 97; 3.02b End)
PADPOS  label byte                      ; 3.00 (272): an even BSSPAD -
PADN = (offset PADPOS - offset ORGSTART) AND 1  ; fName and every slot
BSSPAD  db PADN dup(0)                  ; buffer lands word-aligned
                                        ; (the 267 idiom: no ALIGN, no
                                        ; IF, no $; PADN is 0 or 1)
BSSBASE         equ $                  ; RAM base: first byte past the image
fName           equ BSSBASE                   ; 65 bytes (12) - numeric equ
                                        ; (from $): UNTYPED, like 2.14 -
                                        ; BSSPAD as an alias would type
                                        ; the whole buffer chain BYTE and
                                        ; break the word cache reads
lBuf            equ fName+66                   ; 3.00 (272): was +65 - the
                                        ; even pad above makes +66 word-
                                        ; align lBuf (SLOTSZ: LBUFCAP
                                        ; chars + NUL + length at 255 (47/66))
stBuf           equ lBuf+SLOTSZ                ; 96 bytes (4)
bBuf            equ stBuf+96                   ; BUFSZ bytes (6)
cache           equ bBuf+BUFSZ                 ; CACHE_SZ*4 (100)
svScr           equ cache+CACHE_SZ*4           ; MAXCELLS*2 = 12672 bytes (3.23:
                                                ; scrRows*scrCols*2, clamped at
                                                ; Init; was 60 rows * 160 = 9600)
popSave         equ svScr+SCRBYTES             ; HLP_H*WWIN*2 (33)
vCache          equ popSave+HLP_H*WWIN*2       ; RSLOTS*SLOTSZ (63/85):
                                        ; slots 0..22 are the file view
                                        ; cache, the near fallback uses all
                                        ; 64 as the STDIN scrollback ring -
                                        ; one buffer, zeroed by Init in file
                                        ; mode (fix 97); 3.76: STDIN does
                                        ; NOT clear it (the far ring cannot
                                        ; be cleared cheaply, so RingPaint's
                                        ; blank guard replaced the clear for
                                        ; BOTH ring flavors - a slot is only
                                        ; read after the line that owns it
                                        ; was parsed into it). 3.76b: the
                                        ; definition stays THIS expression -
                                        ; an assembly-time paragraph pad
                                        ; (`=` + AND over these $-derived
                                        ; equates) hit ASMC's A2026 "constant
                                        ; expected" (the fix-272 rule: BSS
                                        ; values are offset-typed, and AND
                                        ; and division demand absolutes), so
                                        ; RingInit rounds the near fallback's
                                        ; paragraph index at RUNTIME instead
vPos            equ vCache+RSLOTS*SLOTSZ       ; VPOSN*4 (64)
vTag            equ vPos+VPOSN*4               ; 3.20: VPOSN*4 - the exact
                                                ; 32-bit line number each
                                                ; vPos entry holds (reads
                                                ; validate before use)
tBuf            equ vTag+VPOSN*4               ; 264 bytes (30; 3.00 (272):
                                        ; was 128 - the 7160h/CL=02h
                                        ; long-name buffer needs 261)
hxBuf           equ tBuf+264           ; 512 bytes (2.02b: was 16, overflowed
                                        ; by DetectBinary's 512-byte probe)
infoBuf         equ hxBuf+512           ; 560 bytes: 7 lines * 80 (2.02c info popup)
BMEMTOP         equ infoBuf+560        ; last RAM byte the program owns
end
