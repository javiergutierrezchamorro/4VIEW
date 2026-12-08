# 4VIEW 3.71

Turbo Vision–style text viewer for DOS, written in assembly (ASMC).

Fast, small, and careful with the machine state: keyboard rate, Ctrl+C flag, BIOS break latch, screen, cursor and mouse are restored on exit.

<img width="720" height="400" alt="image" src="https://github.com/user-attachments/assets/df6a9b91-39a2-4833-9c47-f625cf2c6922" />


## Features

- **Large files** — 32-bit line and file positions; works well past 64 KB
- **Text and hex views** — toggle with Alt+H; hex shows offset, hex dump and ASCII
- **Word wrap** — toggle with W (text mode)
- **Navigation** — line, page, Home/End, horizontal shift; End is exact (last page, text and hex)
- **Search** — find / scan forward and backward; case-insensitive and case-sensitive variants; F3 / F9 repeat
- **Go to line** — G, 1-based line number
- **Bookmarks** — Ctrl+Y set, Alt+Y jump (file mode)
- **Mouse** — wheel and clicks scroll; scrollbar thumb is drag-aware
- **Print** — Ctrl+P to PRN
- **Info** — I shows file name, size, lines, position, mode
- **STDIN / pipes** — no filename: view redirected or piped input
- **LFN** — long file names when the DOS supports them
- **Idle sleep** — HLT while waiting for keys (low CPU); INT 28h keeps TSRs alive
- **Key-repeat coalesce** — held keys drain the BIOS ring and paint once per burst
- **Typematic boost** — 30 cps / 250 ms on AT+ after a safe proof that the BIOS get/set works; original rate restored on exit when proven. The keyboard is only reprogrammed once it has been silent, and the silence wait sizes itself to the active delay/rate pair (3.70: the old fixed ~330 ms window could fire while a slower pair - e.g. the factory 500 ms/10.9 cps - still had a repeat pending, colliding with the probe or the exit restore). Every send is checked against the BIOS transmit-error flag and resent; the exit restore is also read back and resent if it does not match. 3.71: the EXIT wait is sized to the pair that is actually live - the fast 250 ms/30 cps pair when the boost landed (svType=1), so a normal exit pays ~330 ms again instead of the user pair's slower window
- **Dual builds** — 8086 (`-0`) and 386+ (`-3`) from the same source

## Keys

| Key | Action |
|-----|--------|
| ↑ / ↓ | Scroll one line |
| PgUp / PgDn | Scroll one page |
| Home / End | Top / bottom of file |
| ← / → | Shift window one column |
| Ctrl+← / Ctrl+→ | Shift ten columns |
| F / S | Find / scan forward |
| \` / ^ | Find backward |
| ' / V | Scan backward (case-sensitive) |
| F3 / F9 | Repeat last find / back-find |
| G | Go to line N |
| Alt+H | Toggle hex view |
| W | Toggle word wrap |
| I | Info popup |
| Ctrl+Y / Alt+Y | Set / go to bookmark |
| Ctrl+P | Print |
| F1 | Help |
| F10 | About |
| ESC | Exit |

Mouse: wheel scrolls; left-click scrollbar jumps; drag the thumb; right-click scrolls one line down.

## Build

Requires [ASMC](https://github.com/nidud/asmc) with SMART.INC.

```bat
asmc -0 -bin 4VIEW.ASM
ren 4VIEW.BIN 4VIEW.COM

asmc -3 -bin 4VIEW.ASM
ren 4VIEW.BIN 4VIEW386.COM
```

- **`-0`** — 8088/8086-compatible COM  
- **`-3`** — 386+ COM (native 32-bit ops, dword scroll paths, `REP MOVSD`)

No external linker. Output is a DOS `.COM`.

## Usage

```
4VIEW [filename]
4VIEW386 [filename]
type big.txt | 4VIEW
```

No argument: read STDIN (pipe or redirect). `-h` / `/?` show help and exit.

## Exit restore

On every clean exit (including open errors):

1. Mouse sprite hidden during restore, then **shown** again if a driver was present  
2. Original video mode (if forced) or saved text screen  
3. Cursor shape and position  
4. BIOS keyboard ring emptied (no typematic leftovers in the shell)  
5. BIOS Break latch cleared  
6. Wait for the keyboard to go silent (ESC release / repeats), then the original typematic delay/rate (only if the startup probe proved the BIOS get; resent if the BIOS reports a transmit error or the read-back differs)  
7. Ctrl+C check flag restored  
8. File handle closed  

## Architecture (short)

- **Reader** — 12 KiB block buffer (`BUFSZ`), `SeekSoft` in-block arithmetic, `RdLine` SWAR/pair scanners  
- **Line cache** — 64-entry ring of file offsets + tags (`vPos` / `vTag`) for fast Up/PgUp after End  
- **View cache** — per-row slots for the visible page; hot Up/Dn slide VRAM and paint one row  
- **End / Goto** — known-line path uses the ring; unknown runs `CountFull` / `WalkMax` with ESC abort and progress bar  

## Recent fixes (3.50–3.71)

| Ver | Summary |
|-----|---------|
| 3.50 | ScrUp `cCnt` underflow guards; hang at EOF when scrolling up/down |
| 3.51 | `SeekSoft @@hard` loads full 32-bit `curPos` before SEEKBACK |
| 3.52 | End landing `vPos` note stored low then high (last page missing) |
| 3.53–3.54 | 386 dword loads on scroll/search/End/DrwCnt hot paths |
| 3.55 | Keyboard path: `KeyAvail`/`EatEsc` DS=40h; Done shows mouse |
| 3.56 | Full review; Goto + DrwDn1 dword |
| 3.57 | Full audit + critical End KNOWN ESC-abort fix; dead label removed |
| 3.58 | Dead DoSearch hexMode guard; MousePoll 386 shl; Ctrl+Right LEA |
| 3.59 | Binary boot skips text LoadFirst; DetectBinary in-place probe; unsigned column clamp |
| 3.60 | DetectBinary 386 DEC/JNZ; full pass clean |
| 3.61 | GoLine 386 ESI order fix + warm-start from vPos ring; WrCntRow 386 pair store |
| 3.62 | smart.inc leverage (movzx, multi push/pop, MousePoll shifts) |
| 3.63 | Init ring zeroed vPos+vTag (latent tag-0 junk); more movzx folds |
| 3.64 | POS2CUR macro (15 sites); dead stores after Cpy; rIdx branchless wrap |
| 3.65 | **Critical**: End `@@epg` note-walk stop hoist reverted (register not invariant → hang near EOF) |
| 3.66 | Full re-review; Init `movzx` consistency; README current |
| 3.67 | **End `@@epg` true hoist**: park stop in DI (pushed across loop); no hang class |
| 3.68 | **Keyboard slowdown after exit (~1 in 5 runs)**: the typematic probe/restore raced the break code of the key being released (Enter at launch, ESC at exit). New `KbQuiet` (temporary INT 9 counter, removed before returning) waits for keyboard silence; `KbSetup` runs after the first paint; `KbSet` checks `KB_ERR` and resends; Done flushes the ring after the wait |
| 3.69 | Typematic restore verified by read-back and resent on mismatch; startup proof retried up to 3 times |
| 3.70 | **386 keyboard still slow after exit (~"algunas veces")**: the silence wait was fixed-size (6/3 ticks) while the ACTIVE pair was the user's - a slow pair's first repeat (up to 1000 ms away) landed inside the probe/restore. `KbQuiet` now takes the pair in AX and derives one bound B = max((BH+1)·5+1, 10 if BL ≥ 11h) ticks; `KbSetup` reads the pair before waiting; the PC/XT model check runs first (no wait at all) |
| 3.71 | Full pass. **Exit wait sized to the ACTIVE pair**: Done only waits when the boost landed (svType=1 = proof the fast pair is live), so it passes 0300h (B=6 ticks, ~330 ms) instead of the user pair's B=6..21 (up to ~1.15 s) - exit gets 275..820 ms faster on every AT+ restore. Dead `uses` dropped (`DrwSt` CX, `HexDraw` AX BX CX DX SI DI - six push/pop pairs per hex repaint). RingPaint's movzx conversion candidate REJECTED with a documented trap: smart.inc's movzx never shifts, `movzx + shl ax,8` re-expands the 8-shift chain on the 8086. New CFG stack-depth walk clean on all 59 procs; 3.70 keyboard contract re-verified line by line |

## License

Free to use, modify and distribute.

Copyright (c) 2025–2026 Javier Gutiérrez Chamorro (Guti)
