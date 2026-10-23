# Short-session hit area — 2026-10-20

The minimum transparent hit area is now one **total13m20s** band, matching16pt at Day's72pt/hour scale. Week's56pt/hour scale produces112/9pt (about12.44pt), not16pt. It is not13m20s on each side.

`TimelineSessionHitArea.height` is shared by Day, Compare, Week's visible hit frames and Week's native session-target frames, without platform guards. Both Mac and iOS use it. Actuals retain their original top anchor and width; the extra height extends downward. Visible cards taller than the minimum keep their full hit area. Plan geometry, visible card heights and stored durations are unchanged; Day's existing running-timer minimum follows the same policy.

Verification:

- Runtime RED: reproducing the previous32pt minimum failed the new time-span test.
- GREEN: `TimelineSessionTargetLookupTests` checks both scales,10min inside/14min outside, no upward or sideways expansion, longer40pt blocks unchanged, and existing overlapping-target ordering.
- macOS Debug and generic iOS Simulator builds passed.
- Full standalone suite:68 passed,0 failed. Independent scoped review found no blocking issue; real-device touch behavior was not covered by that review.
- No physical-iPhone interaction test or installation was performed. The running Mac app was not restarted. This is a code change, not an iCloud preference; a new app build must be installed on the phone.

Logs: `/tmp/daytimeline-short-hit-Ucx4On/`.
