# utterance

Text to be read aloud, and the sound that comes back. Plain functions, no model.

| File | What |
|---|---|
| `sentences.blood` | `sentences`: cuts a text for a voice model and for captions |
| `spoken.blood`, `money.blood`, `dates.blood`, `numbers.blood` | `spoken`: numbers, money, dates, units and short forms in words, in Indonesian and English |
| `join.blood` | `Joined`: spoken pieces behind each other, with pauses |
| `recording.blood` | `recording`: a WAV from a program or server that Crastu does not know, with limits on its rate and length |

## What `spoken` does not read well

It looks at signs and the word before, not at the meaning. Write these out in the script:

- English dates such as `8/17/26`: the order is not known, so the numbers are only said one after the other.
- `M` is a milliard behind rupiah and a million behind other money, also in an Indonesian text. Behind a plain number (`10M`, `10K`) it stays a letter.
- A range with spaces is one only with money, and then only when the second amount has `juta` or the like, or points between its thousands. `10 - 15 orang` keeps its dash.
- `8am-5pm`, `90s`, `1990-an`, `5/10` and other fractions than halves, thirds and quarters.
- Scores are known only behind `skor`, `menang`, `kalah`, `unggul` and `imbang`, so `menang 10-15 kali` is said as one. English says `to`.
- Postal codes only behind `kode pos`, `zip code` and `postal code`. Account numbers, plates and serial numbers are said as numbers.
- Roman numbers, mathematics, chemical formulas, web and mail addresses.
- Telephone numbers that begin with neither `0` nor `+`, and those with the area in brackets behind the country, such as `+1 (555) 123-4567`.
- Addresses of computers such as `192.168.100.200` in Indonesian: groups of three digits are thousands.
- The second of two scores: `21-19, 21-17`.
