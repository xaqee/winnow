# Similar-file calibration

**Status: uncalibrated.** The shipped thresholds are `SimilarityThresholds.conservativeDefaults`
(`Packages/ClearSpaceKit/Sources/SemanticSimilarity/SimilarityThresholds.swift`), calibration revision
`uncalibrated-defaults-1`. They are hand-picked conservative values. No labeled evaluation run has been
recorded, so don't describe them as calibrated or quote an accuracy for them. That changes only when a
run is recorded at the end of this page.

Every similar-file result records the calibration revision in `NearDuplicatePair.analysisRevision`, for
example `minhash128-w4+text-1+cal:uncalibrated-defaults-1`. `SimilarityThresholds.calibrationRevision(inAnalysisRevision:)`
reads it back. Treat a result whose revision differs from the running build's, or has no `+cal:` part, as stale.

Similar files are review-only and are never deletion proof. Nothing here changes files.

## What is tunable

| Media | Thresholds (defaults) |
| --- | --- |
| Pictures | size ≥ 30,000 B; both sides ≥ 64 px; dHash candidate distance ≤ 6 of 64 bits (the 8-band index caps this at 7); aspect ratio within 3%; bucket ≤ 400; 3 candidates per picture; distance > 2 also needs Vision feature distance ≤ 0.55; likely copy needs distance ≤ 2 and a re-encode (other size or format, or feature distance < 0.08) |
| Documents | 1,000 B to 100 MB; ≥ 300 characters and ≥ 8 shingles; bucket ≤ 200; MinHash similarity ≥ 0.5 related, ≥ 0.75 edited version, ≥ 0.9 likely copy (only when numbers and dates match) |
| Videos | size ≥ 2,000,000 B; duration ≥ 1 s; durations within 1 s; aspect ratio within 3%; every sampled frame ≤ 8 bits apart |

Algorithm parameters aren't thresholds: the 64-bit hash, 128 MinHash permutations in 32 bands, 4-word
shingles, 3 video frames, thumbnail sizes, and text budgets. To change any of them you need a new
analyzer revision.

## Build the evaluation set

- **Licensed and consenting only.** Use files you created, files licensed for this use, or files whose owner
  gave written consent. Never use customer files. Keep the set on local disk and record each family's
  source, licence and consent.
- **Group by content family.** Every derivative of one original (copies, exports, crops, edits, scans,
  re-encodes) shares a `family`. Split *by family* into a tuning part (for sweeps) and a held-out part
  (used once to confirm the chosen values), so near-copies never sit on both sides. The tool warns
  when a file appears in more than one family or a pair has no family.
- **Cover section 8.9.** Include screenshots, receipts, multilingual text, scans, invoices with changed totals,
  contracts from the same template, subtly changed paragraphs, image crops, edited photos, silent videos,
  alternate audio tracks, and corrupted media. Add hard negatives too: the same template with different
  content, the same scene in a different shot, and burst photos. Without enough negatives, a precision
  figure says little.
- **Label each pair** as `likelyCopy` (same content in a different encoding, size or format), `editedVersion`
  (meaningful differences such as numbers, wording or crop), `related` (same topic, template or scene, not
  a copy) or `different`. Use two reviewers. Resolve disagreements or drop the pair, and note which you did.
- Byte-identical pairs are reported as *not measured* because the exact-duplicate engine handles them.
  Scanned PDFs without a text layer are *not measured* too, because the finder does no OCR.

## Manifest

```json
{
  "name": "tuning-2026-11",
  "pairs": [
    { "a": "invoices/0412.pdf", "b": "invoices/0412-print.pdf", "label": "likelyCopy", "family": "inv-0412" },
    { "a": "invoices/0412.pdf", "b": "invoices/0413.pdf", "label": "editedVersion", "family": "inv-0412", "media": "document" },
    { "a": "photos/beach-1.heic", "b": "photos/beach-2.heic", "label": "related", "family": "beach-burst" }
  ]
}
```

A bare list of pairs also works. Relative paths resolve against the manifest's folder, and symlinks aren't
followed (the scanner doesn't follow them either). `media` (`image`, `document` or `video`) is an optional check.
Unknown keys, unknown labels, and two entries for the same pair are rejected.

The tool runs the real finder over all files in the manifest, the way a scan does. Byte-identical files are
excluded and the scan's size limits and caps apply. Results on pairs you didn't label are listed as
*unlabeled results* and not scored. Label them, or confirm they are expected.

## Run

From the repository root. If `xcode-select` points somewhere other than the pinned Xcode, prefix the
commands with `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer`, as `Scripts/env.sh` does.

```sh
cd Packages/ClearSpaceKit
swift run -c release clearspace-similarity-eval --manifest /path/to/pairs.json
swift run -c release clearspace-similarity-eval --manifest /path/to/pairs.json --sweep /path/to/candidates.json
swift run -c release clearspace-similarity-eval --manifest /path/to/pairs.json --format json > report.json
```

A sweep file is a list of candidates. Each candidate needs its own `calibrationRevision`, and fields you
leave out keep their defaults:

```json
[
  { "calibrationRevision": "sweep-docs-strict-1", "document": { "likelyCopyMinSimilarity": 0.95 } },
  { "calibrationRevision": "sweep-img-tight-1", "image": { "candidateMaxHashDistance": 4, "maxFeatureDistance": 0.45 } }
]
```

The shipped defaults are always evaluated first as the baseline. Invalid candidates are refused rather than
evaluated, for example an image distance above 7 or document similarities out of order. The tool only reads:
metadata, text, thumbnails and frames. It writes only to standard output. Exit status is 0 when it evaluated,
1 when the manifest or a candidate was refused, and 2 for a usage error.

## Read the report

For each media kind and relationship, the report gives TP, FP, FN, precision and recall. It also gives a
confusion matrix (label × finder result), the rate of *related or different pairs shown as a copy or edit*,
pairs not measured with reasons, and unlabeled results. Every rate prints as `numerator/denominator` with a
Wilson 95% interval. Pairs that weren't measured are left out of the denominators and listed separately.
Never quote a percentage without its denominator.

## Gate for changing a threshold

1. Sweep on the tuning split and choose a candidate.
2. **A person reviews relationship precision** for each media kind, and reads every false positive in the
   *disagree* list. Precision is the gate: the feature is review-only, and a wrong *likely copy* invites
   someone to remove something unique. Recall is secondary. Better recall never justifies worse precision.
3. Run the chosen candidate once on the held-out split. Compared with the baseline, `likelyCopy` and
   `editedVersion` precision must not drop, and *related or different shown as a copy or edit* must not rise.
   Don't change a media kind's values when the relevant denominators are small: the interval is too wide to
   tell candidates apart.
4. Change `conservativeDefaults` in code, give it a new `calibrationRevision` (for example
   `calibrated-2026-12-docs-1`), update the defaults test on purpose, run `Scripts/test.sh`, and record the
   run below. The tool never applies values itself.

## Known limits

- Document candidates come from probabilistic LSH. With 32 bands of 4 rows, a pair at similarity 0.5 shares a
  bucket about 87% of the time. At 0.3, about 23%. Lowering `relatedMinSimilarity` therefore adds little recall.
- Vision feature distances depend on the OS's feature-print model. Record the macOS version with each run;
  results may differ between macOS 26 and 27. This hasn't been measured.
- The tool can't know sync roots. It refuses dataless placeholders, but evaluates downloaded files in a sync
  root that a scan would skip.
- Every video is decoded once to check that its frames are readable, so large video sets are slow.

## Recorded runs

| Date | calibrationRevision | Held-out set (families / pairs) | macOS | Reviewer | Result |
| --- | --- | --- | --- | --- | --- |
| — | `uncalibrated-defaults-1` | none | — | — | Shipped defaults. No labeled run recorded. |
