# macOS Storage Cleaner: Market Analysis and Native App Architecture

**Research date:** 24 October 2026  
**Document type:** Product specification and implementation architecture  
**AI feature revision:** 24 October 2026 — on-device categorization, semantic discovery, and near-duplicate review included in release 1.  
**Working product name:** ClearSpace Mac — placeholder; check trademark and domain availability before naming the product.  
**Recommended implementation:** Native Swift + SwiftUI + selective AppKit, local SQLite index, user-reviewed cleanup, Developer ID distribution.

## 1. Recommendation

Build a **storage analysis and cleanup utility** that helps users understand what occupies their Mac, identify genuinely redundant files, and remove selected items with a clear recovery path. Include on-device AI categorization and AI-assisted duplicate discovery alongside verified duplicates, large files, known regenerable caches, and developer build artifacts. AI organizes findings and suggests relationships; the cleanup engine independently validates every approved operation.

The opportunity is credible, but competitive. A generic cleaner offering only cache deletion is weak against established paid products, free uninstallers, and macOS's own Storage settings. The strongest positioning is:

> Understand every cleanup recommendation. Keep control of your files. Process everything locally.

This is a product recommendation inferred from the competitor landscape, not evidence that competitors lack these capabilities. Differentiation must be validated through hands-on comparison and customer interviews.

Recommended decisions:

| Area | Decision |
| --- | --- |
| Product | Storage analyzer, AI categorization, verified duplicates, AI near-duplicate discovery, and conservative cleanup manager |
| First distribution | Signed, notarized Developer ID app downloaded from your website |
| Initial hardware | Apple silicon Macs; no Intel commitment for release 1 |
| Minimum OS | macOS 26; adopt the macOS 26 design (Liquid Glass) directly, availability checks only for newer interfaces |
| Development toolchain | Xcode 27.1 stable, Swift 6.4 compiler, Swift 6 language mode, according to Apple's retrieved current matrix |
| UI | SwiftUI with AppKit bridges for native desktop interactions |
| Architecture | Modular monolith, local Swift packages, dependency injection |
| Persistence | SQLite through GRDB |
| File processing | Local scanning and AI inference only; no file uploads or remote inference |
| AI baseline | Bundled Core ML classifier, Vision, Natural Language, and local similarity indexes |
| Generative enhancement | Optional local SystemLanguageModel on supported macOS with runtime availability checks |
| Cleanup authority | One serialized cleanup executor; no privileged helper in release 1 |
| Cleanup default | Explicit review followed by Move to Trash |
| Scheduling | Scan reminders and optional scans; no unattended deletion |
| Business model | Free useful analysis + paid cleanup convenience; test one-time pricing |

Assumptions: a consumer/prosumer app, small development team, English-first UI ready for localization, and no custom backend for core functions. These are recommended defaults because the request did not specify commercial or distribution constraints.

## 2. Niche and customer analysis

### 2.1 What customers are buying

Users usually encounter a concrete problem rather than a general desire to maintain macOS:

- An OS update, video export, or application installation cannot complete because storage is low.
- Downloads contain years of installers, archives, and repeated attachments.
- Multiple copies of photos or videos exist across folders and external drives.
- Xcode, simulator data, package caches, and build output consume significant space.
- They deleted an application but want to understand what related files remain.
- Storage settings show a large System Data category that is difficult to interpret.

Apple describes System Data as a broad category for files outside more specific categories; it is not a single disposable folder. Apple's own tools already provide storage recommendations and file management. The product must add clearer analysis and workflows beyond those built-in capabilities. [S01]

### 2.2 Target segments

| Segment | Main need | Product emphasis | Commercial hypothesis |
| --- | --- | --- | --- |
| Everyday Mac users | Space for updates, apps, and downloads | Guided scan, plain explanations, reversible action | Large potential audience, strong need for trust |
| Developers | Build artifacts and toolchain storage | Xcode cleanup rules, protected projects, cache cost estimates | Good early adopter segment; technically demanding |
| Creators | Large media and duplicate exports | Fast external-drive scans, previews, similarity review | High storage pain; originals must stay protected |
| Families/multiple Macs | Occasional storage maintenance | Simple licensing, per-user behavior | Multi-Mac purchase opportunity to test |
| IT administrators | Managed cleanup and audit | Policy deployment and fleet management | Separate product scope; not part of release 1 |

Start with developers and everyday users. Creator workflows are supported for ordinary files, but editing managed media libraries is excluded from the first release.

### 2.3 Competitive landscape

This is a representative primary-source review, not an exhaustive audit of every cleaner or a hands-on performance benchmark. Vendor descriptions establish advertised features, not independently verified quality.

| Product | Verified advertised focus | What it means for this product |
| --- | --- | --- |
| CleanMyMac | Broad suite spanning cleanup, applications, optimization, and protection; site advertised pricing from $3.33/month when checked [S02] | Competing on breadth alone is expensive; keep the product focused |
| DaisyDisk | Visual disk-space exploration; site advertised $9.99 purchase when checked [S03] | A polished analyzer is already inexpensive; visual design matters |
| Gemini 2 | Duplicate and similar-file discovery [S04] | Exact duplicates alone are not unique; explain matching and keeper rules |
| Nektony Duplicate File Finder | Duplicate files, duplicate folders, and similar photos, with free and Pro editions [S05] | Meaningful analysis must remain useful before payment |
| AppCleaner | Free drag-and-drop app removal with related-file discovery [S06] | Basic app uninstallation is a feature rather than a standalone advantage |
| OnyX | Maintenance, caches, and system utilities; separate builds for major macOS versions [S07] | OS-specific behavior needs continuing maintenance |
| Pearcleaner | Source-available app cleaner; repository marked development on hold when checked [S08] | Free competition exists; inspect its license before reusing any code |
| macOS Storage settings | Built-in recommendations and category-based management [S01] | Customers need a reason to install and trust another application |

Prices are observed website offers, may be promotional, and vary by region and license terms. Do not hard-code these competitor prices into sales materials without rechecking.

### 2.4 Recommended differentiation

Treat these as positioning hypotheses to validate, not proven competitor omissions:

1. **Explain each recommendation:** owning application, exact path, reason, age, estimated size, rebuild cost, and known uncertainty.
2. **APFS-aware reporting:** distinguish logical size, allocated size, selected bytes, bytes moved to Trash, and measured free-space change.
3. **Duplicate proof:** distinguish byte-identical content from similar images and from filesystem links.
4. **Useful developer mode:** separate build caches from source, archives, credentials, simulator user data, and package stores.
5. **Recovery and history:** per-item result journal and restore assistance where files still exist in Trash.
6. **Permission transparency:** show precisely which folders were scanned and which locations were inaccessible.
7. **Local privacy:** scans, hashes, thumbnails, and recommendations remain on the Mac.
8. **AI organization:** virtual categories such as invoices, screenshots, work documents, and reference media, with user correction and visible evidence.
9. **AI near-duplicate discovery:** surface edited/recompressed images, text/PDF variants, and likely re-encoded video copies; clearly separate these from verified identical files and related content.

Avoid fear-based health scores, fake virus warnings, guaranteed speed boosts, and claims that every cache is harmful. Rebuilding caches can cost time and network traffic; present cleaning as a storage decision.

### 2.5 Market size and commercial validation

No dependable public figure for the revenue of this exact Mac-cleaner subcategory was established in this research. A broad PC-utility market figure would not be a reliable substitute. Do not describe the whole Mac installed base as paying demand.

Use a bottom-up business model instead:

`qualified visitors × download rate × activation rate × paid conversion × realized selling price`

Illustration only: 10,000 qualified visitors/month × 10% download × 50% completed useful scan × 5% paid conversion = 25 purchases. At an assumed $29 purchase price, that is $725 gross receipts before taxes, payment costs, refunds, marketing, and support. These are assumptions, not a forecast or measured niche averages.

Proposed validation:

- Interview 15–20 users across the first two segments; ask what they last deleted and which cleaner they already use.
- Test the analyzer on a consenting beta cohort with different storage conditions.
- Measure time to useful finding, completion rate, support cases, refund reasons, and willingness to pay.
- Validate whether users understand Trash versus space reclaimed without assistance.
- Compare scan coverage and recommendations against macOS Storage and at least three specialist competitors on controlled datasets.
- Stop paid acquisition experiments if contribution after refunds and support does not cover acquisition cost.

**Commercial judgment:** worth testing as a focused paid Mac utility; success is not assured by adding more cleaner features. Distribution, trust, and ongoing OS testing are substantial parts of the work.

## 3. Release 1 product scope

All items marked included belong to the first public release. Development milestones later in the document describe build order, not multiple incomplete product releases.

| Module | Included behavior | Important boundary |
| --- | --- | --- |
| Dashboard | Volume capacity, scanned coverage, categories, recommendations | Never equate all occupied storage with removable storage |
| Guided Scan | Selected folders and supported cleanup locations, progressive results | Read-only until a cleanup plan is approved |
| Disk Explorer | Treemap, directory table, size sorting, path drill-down | Inaccessible space is labeled unknown |
| Cache Review | Versioned rules for known app caches, per-app caches matched by exact bundle ID, and old user logs | No generic deletion of entire Library trees; Apple and system-wide caches are report only |
| Exact Duplicates | Staged hashing, byte verification, keeper selection | Preserve at least one verified survivor |
| AI Categories | Local content classification, smart collections, user corrections, optional explanations | Virtual labels; classification does not move files or prove disposability |
| AI Near-Duplicates | Document variants, renamed/recompressed images, likely video copies | Review-only relationships; distinguish related content from duplication |
| Similar Images | Perceptual fingerprints and local Vision features with manual comparison | Similarity never authorizes automatic deletion |
| Large and Old Files | Size/date/type filters, preview, reveal in Finder | Age alone is not evidence that a file is unused |
| Downloads | Installers, archives, repeated downloads | User review required; no automatic folder purge |
| App Removal | App bundle and high-confidence user-owned related files | Shared containers and ambiguous files protected |
| Developer Storage | Xcode DerivedData, selected logs and known caches | Archives, simulators, source, and credentials protected by default |
| External Drives | Explicitly selected local volumes | No unattended network/NAS scans |
| History and Restore | Per-file cleanup history, restore when possible | No guaranteed recovery after Trash is emptied |
| Exclusions | Folder/file ignore rules, protected keeper folders | Exclusions apply to every scan and cleanup route |
| Menu Bar | Capacity summary, scan access, optional low-space notification | No permanent polling at high frequency |
| Reminders | Optional scan reminders and scans while app is running | No scheduled deletion or promise to wake a sleeping Mac |
| Export | User-initiated local CSV/JSON reports | Paths included only when user elects to export them |

### Explicit exclusions

- Antivirus, VPN, malware removal, RAM cleaning, CPU optimization, or battery repair.
- Root daemon, SIP bypass, private APIs, and modification of the sealed system volume.
- System-wide cache sweeps, Spotlight rebuilds, Time Machine snapshot deletion, or APFS manipulation.
- Editing Photos/Music libraries, Mail stores, messaging databases, VM disks, or browser profile databases.
- Secure erase/shredding promises on SSD/APFS.
- Automated removal of application CPU architectures, languages, signatures, plug-ins, or system extensions.
- Replacing duplicate files with symlinks, hard links, or APFS clones.
- Deleting data in iCloud Drive, Dropbox, OneDrive, or other sync roots in release 1.

## 4. Latest verified technology baseline

Apple's current retrieved release feed lists Xcode 27.1 as a stable release dated 15 October 2026, while Xcode 27.2 is marked RC. Its requirements matrix pairs Xcode 27.1 with Swift 6.4 and a macOS 27 SDK. Use the stable toolchain, not the RC, for production. [S09][S10]

| Component | Baseline | Purpose |
| --- | --- | --- |
| Xcode | 27.1 stable | Build, profiling, signing, testing |
| Swift | 6.4 compiler, Swift 6 language mode | Strict concurrency and native implementation |
| Build SDK | macOS 27 SDK bundled with stable Xcode | Build against current platform APIs |
| Deployment target | macOS 26.0 | Raised from macOS 15 (November 2026) to adopt the macOS 26 design system without fallbacks |
| Architecture | arm64 for first release | Apple silicon testing scope |
| UI | SwiftUI, Observation, AppKit from selected SDK | Desktop UI and native integration |
| Persistence | GRDB 7.11.1 + system SQLite | Batched indexing and SQL analysis [S11] |
| Updater | Sparkle 2.10.0, direct edition only | Signed app updates [S12] |
| Hashing | CryptoKit SHA-256 | Streaming content fingerprints |
| Media | ImageIO, Quick Look, Vision, AVFoundation | Thumbnails, previews, similarity, media properties |
| ML inference | Core ML + Natural Language, bundled versioned models | Content categorization and text features [S22][S23] |
| Model training | Create ML during development | Train and evaluate the shipped category classifier [S22] |
| Content extraction | PDFKit, bounded text readers, Vision OCR | Local document/image text extraction [S25][S26] |
| Generative labels | Foundation Models / explicit local SystemLanguageModel; macOS 26+ availability gate | Optional structured labels and explanations [S24] |
| Similarity retrieval | Local candidate buckets, vector BLOBs, bounded top-K reranking | App-owned index; no vector server or mandatory extension |
| File access | Foundation, Darwin, UniformTypeIdentifiers | Enumeration, metadata, Trash, type identification |
| Change tracking | FSEvents | Invalidate local index after directory changes [S13] |
| Login behavior | ServiceManagement / SMAppService | User-enabled launch at login [S14] |
| Diagnostics | OSLog, signposts, Instruments | Local logging and performance profiling |
| Tests | Swift Testing + XCTest/XCUITest | Engine tests and native UI tests |
| Dependency management | Swift Package Manager | Reproducible package resolution |

Apple frameworks do not need independent package version pins: they ship with the SDK/OS. Pin GRDB and Sparkle exactly, commit `Package.resolved`, and record `xcodebuild -version` and `swift --version` in a checked-in toolchain document. Recheck official release pages at implementation kickoff; upgrade through review and regression tests rather than allowing floating dependency versions.

The newest build SDK does not require the deployment target to equal the newest OS. macOS 26 is the minimum so the app can use Liquid Glass, concentric shapes and the macOS 26 toolbar and bar APIs without a second design for older systems; use APIs newer than macOS 26 only behind availability checks and maintain fallbacks. If supporting Intel later, add a separate compatibility and performance gate before claiming universal support.

### Why this stack

Native tools offer direct access to macOS file permissions, Finder integration, Quick Look, accessibility, menu bar behavior, and Instruments. Flutter, Electron, a web frontend, Rust, and a custom C++ scanning engine add complexity without an established need here.

Choose GRDB over SwiftData for the large file index because this design needs explicit SQL grouping, bulk writes, migrations, bounded queries, and explainable query plans. SwiftData is viable for smaller apps but is not required merely because it is newer.

Use on-device models for categorization and duplicate-candidate retrieval. A bundled trained Core ML classifier provides the baseline, with Vision and Natural Language features for similarity. An optional local language-model adapter can improve labels and explanations when available. Deterministic, reviewed policy remains responsible for cleanup safety; AI outputs never grant file access or deletion authority. Section 8 defines the complete AI pipeline and fallbacks.

## 5. Distribution and permissions

### 5.1 Primary edition: direct Developer ID distribution

Ship a normal user application with hardened runtime, Developer ID signing, notarization, and stapling. Apple documents notarization requirements for Developer ID distribution. [S15]

For the direct edition, disable App Sandbox to support broader user-owned cache and app-related workflows. This does **not** grant root access or bypass TCC, Unix permissions, SIP, restricted locations, or future macOS access controls.

Start with an `NSOpenPanel` folder selection. The product must remain useful when broad access is not granted. Offer an explanation of Full Disk Access only when a user requests a feature that needs it; do not make it an onboarding demand.

Apple announced on 2 October 2026 that additional Full Disk Access controls will require very explicit user action. The announcement does not define a complete replacement API contract. Do not invent one or build a dependency on a presumed bypass. Validate actual behavior on every supported OS version. [S16]

### 5.2 Access model

| Mechanism | What it means | Implementation |
| --- | --- | --- |
| User-selected scope | A user chooses folders they want analyzed | Persist locators/bookmarks and reauthorize when needed |
| App Sandbox | Separate application access restrictions | Mandatory design constraint if a Mac App Store edition is added |
| Security-scoped bookmarks | Persistent access to selected resources where required | Balance start/stop access, detect stale bookmarks, scope leases to active work |
| TCC / Full Disk Access | Privacy authorization for protected data | Explain need and handle denial; never assume it overrides other restrictions |
| POSIX permissions/ACLs | Filesystem access control | Treat access failures as skipped items |
| SIP and sealed system | Platform protections | Never bypass or modify |

Do not claim there is a public API that silently grants Full Disk Access. Avoid probing private Mail/Messages/browser stores to infer global permission. Track actual errors per operation and show coverage. A user can always reselect a readable folder.

### 5.3 Mac App Store edition is a separate capability decision

Mac App Store apps must satisfy Apple's sandbox and review rules. [S17] Full Disk Access must not be treated as a way around App Sandbox. Folder access and system-cleaning coverage will differ from the direct edition.

If an App Store version is pursued later, keep the shared engine and use build-time adapters:

| Capability | Direct edition | Sandboxed store edition |
| --- | --- | --- |
| Selected-folder analyzer/duplicates | Included | Design for authorized selected folders |
| Broad app caches and leftovers | Where OS permissions allow | Limited; validate rather than promise parity |
| Updates | Sparkle | App Store |
| Payment | External checkout and signed license | StoreKit entitlement adapter |
| Root/system cleaning | Excluded | Excluded |

Do not present direct distribution as App Review approval or notarization as a guarantee that the app cannot harm user data.

## 6. Architecture and module boundaries

Use one application process initially. Keep read-only discovery and mutation in separate modules; only CleanupExecution can call the file mutation adapter. Crash isolation through XPC can be added if profiling or reliability data warrants it, but release 1 does not need a privileged service.

```mermaid
flowchart TD
    UI["SwiftUI and AppKit UI"] --> APP["Application use cases"]
    APP --> SCAN["Scan coordinator"]
    APP --> PLAN["Cleanup planner"]
    SCAN --> READ["Read-only filesystem adapter"]
    SCAN --> ANALYZE["Duplicate and cleanup analyzers"]
    SCAN --> AI["Read-only AI coordinator"]
    AI --> FEATURES["Content extraction and local inference"]
    FEATURES --> INDEX
    ANALYZE --> INDEX["Local SQLite index"]
    PLAN --> POLICY["Safety policy"]
    PLAN --> EXEC["Serialized cleanup executor"]
    EXEC --> POLICY
    EXEC --> WRITE["Trash and restore adapter"]
    EXEC --> JOURNAL["Durable action journal"]
    READ --> ACCESS["Scope and permission manager"]
    WRITE --> ACCESS
```

### 6.1 Suggested repository

```text
ClearSpaceMac/
  App/
    Composition/
    Navigation/
    Features/
      Dashboard/
      DiskExplorer/
      CacheReview/
      Duplicates/
      SimilarImages/
      SmartCategories/
      AINearDuplicates/
      LargeFiles/
      Downloads/
      Applications/
      DeveloperStorage/
      History/
      Settings/
    Resources/
  Packages/
    Domain/
    Application/
    FileAccess/
    ScanEngine/
    DuplicateEngine/
    ImageSimilarity/
    ContentExtraction/
    Categorization/
    SemanticSimilarity/
    ModelManagement/
    CleanupRules/
    CleanupPlanning/
    CleanupExecution/
    Persistence/
    NativeIntegration/
    Licensing/
    TestSupport/
  Tests/
    Unit/
    Integration/
    UI/
    Performance/
  Fixtures/
  Config/
    Direct.xcconfig
    Entitlements/
  Scripts/
    build.sh
    test.sh
    notarize.sh
    release.sh
  Documentation/
    Toolchain.md
    RuleCatalog.md
    ThreatModel.md
    ReleaseChecklist.md
```

### 6.2 Responsibilities

| Module | Owns | Must not do |
| --- | --- | --- |
| Domain | Immutable IDs, findings, rules, plans, errors | Import SwiftUI or perform filesystem writes |
| Application | Use cases and cancellation orchestration | Embed deletion heuristics in views |
| FileAccess | Enumeration, scope leases, stat/read adapters | Decide what should be removed |
| ScanEngine | Traversal, incremental refresh, coverage | Delete files |
| DuplicateEngine | Fingerprints and verified groups | Auto-remove all matching paths |
| ContentExtraction | Bounded PDF/text/OCR/image/video features with coverage metadata | Run document macros, scripts, or unbounded decoding |
| Categorization | Predicted virtual labels, evidence, and user overrides | Convert a category into a cleanup safety rule |
| SemanticSimilarity | Candidate retrieval, pair evidence, document/video relationship labels | Promote semantic similarity into byte-equality proof |
| ModelManagement | Local models, revisions, availability, scheduling, integrity | Select a remote provider or download arbitrary executable code |
| CleanupRules | Versioned known-location definitions | Execute shell code from rules |
| CleanupPlanning | Selection, dependency checks, immutable plan | Treat scan results as permanently valid |
| CleanupExecution | Fresh validation, serialized Trash/restore | Fall back to permanent deletion after an error |
| Persistence | SQL, migrations, journals, bounded queries | Expose live database handles to views |
| NativeIntegration | Finder, Quick Look, menu bar, login/reminders | Run hidden persistent cleanup |

Expose narrow protocols such as `ReadOnlyFileSystem`, `MutationFileSystem`, `ScanRepository`, `AccessScopeProvider`, `SafetyEvaluator`, `Clock`, and `LicenseVerifier`. Inject concrete adapters at the composition root.

### 6.3 Concurrency model

- `@MainActor` presentation models use Observation and hold only visible, paginated results.
- `ScanCoordinator` actor owns scan state and cancellation. Blocking filesystem work runs on dedicated bounded worker queues, not on MainActor or an unbounded set of Swift tasks.
- Start with one enumeration worker per volume and one or two file-reading/hash workers per local SSD. Treat counts as tuning defaults, not proven limits.
- One writer batches index updates. Use a GRDB database pool for bounded reads and serialized writes.
- `CleanupExecutor` actor permits one active mutation batch. A shared application lock prevents conflicting restore/uninstall/cleanup operations.
- Export progress through a bounded/coalescing async stream. Throttle UI progress to about 5–10 updates/second.
- Keep file streams, decoders, and mutable Foundation objects inside their worker isolation boundaries. Pass immutable `Sendable` values between modules.
- Check cancellation between directory batches and read chunks; do not launch a task per file.
- `AIAnalysisCoordinator` schedules content extraction and local inference after the metadata scan. Begin with one heavy AI job at a time, bounded batches, and lower priority than foreground browsing or cleanup. Run model inference on its own worker isolation boundary. A missed inference deadline discards the result and stops scheduling more work; synchronous in-process decoders may not be instantly cancellable.
- Pin analysis to file fingerprints, scope authorization, extractor revision, and model revision; a file change cancels or invalidates dependent predictions and similarity links.

## 7. Filesystem scanner and storage accounting

### 7.1 Scan pipeline

1. Resolve selected roots and access leases; identify volume and filesystem properties.
2. Remove overlapping roots so a child is not counted twice.
3. Capture a change-event baseline before traversal where available.
4. Enumerate metadata using prefetched URL resource keys and bounded batches.
5. Apply exclusions, package boundaries, volume boundaries, and cloud-provider exclusions before reading content.
6. Persist entries and errors, then build directory aggregates.
7. Run supported analyzers over indexed candidates.
8. Reconcile changes observed during the scan; rescan dirty regions or mark the result incomplete.
9. Publish completed coverage only for successfully reconciled roots.

Record regular files, directories, symbolic links, aliases, packages, errors, and unsupported entries distinctly. Metadata failure must not become a zero-byte success.

Default traversal rules:

- Do not follow symlinks or Finder aliases.
- Treat `.app`, `.photoslibrary`, project bundles, VM bundles, and other packages as opaque by default.
- Do not cross mount points without explicit volume inclusion.
- Skip network volumes and active cloud-provider roots in release 1.
- Skip known provider placeholders before attempting hashes or previews; some providers can download content on read, so unknown provider locations also require exclusion.
- Preserve original names and case; do not lowercase or Unicode-normalize a path for identity.
- Handle files disappearing, changing ownership, or being renamed as normal scan errors.
- Never scan or hash the app's own index, journal, update files, or temporary workspace as cleanup candidates.

### 7.2 File identity

Store volume identity plus resource identifier/inode information where available, together with size, modification/change timestamps, file type, and scan generation. Identifiers can be reused; a remembered inode is not permanent authority.

Use a separate path-entry table because multiple paths can refer to one inode. Distinguish:

- Multiple hard links to the same object: do not report them as independent duplicate storage.
- Independent byte-identical files: candidates for reviewed removal.
- APFS clones sharing extents: content may be equal while incremental space savings remain unknown.
- Sparse/compressed files: logical length differs from allocation.

### 7.3 Honest byte reporting

Apple exposes allocated-size resource values; these may include metadata and can be unavailable. [S18] Their presence does not provide a universally accurate exclusive-block count for APFS clones or snapshots.

| UI metric | Definition |
| --- | --- |
| Logical size | File content length |
| Allocated estimate | Available OS-reported allocation, labeled estimated |
| Selected content size | Logical bytes in the reviewed plan, deduplicated by object |
| Moved to Trash | Items successfully moved; not immediate free storage |
| Potential reclaim | Estimated after final removal; uncertain for shared extents/snapshots |
| Observed free-space change | A before/after volume reading that other activity can influence |
| Unknown/inaccessible | Space outside successful scan coverage |

A Trash move normally does not release occupied storage; Apple explicitly notes that space becomes available after emptying Trash. [S01] Do not show a success headline claiming immediate recovery of all selected bytes.

Maintain separate volume capacity readings and filesystem-tree totals. They need not reconcile because of snapshots, shared container space, reserved/purgeable storage, protected data, and concurrent changes. Never label the residual difference as junk.

### 7.4 Incremental refresh

Use FSEvents as an invalidation signal, not a complete trustworthy inventory or deletion journal. [S13]

- Persist event cursors per root/volume after the associated index transaction is committed.
- Debounce ordinary changes and mark directories dirty.
- Handle dropped events, must-rescan flags, root changes, event history gaps, and cursor invalidation with subtree or full rescans.
- On removable-volume reconnection, verify identity before reuse.
- On permission changes, invalidate coverage and affected findings.
- Do not rely on last-access time as authoritative usage evidence.

## 8. Verified duplicates, AI categorization, and AI duplicate discovery

### Result types and authority

| Result type | Meaning | Allowed cleanup behavior |
| --- | --- | --- |
| Verified identical | Complete byte comparison succeeded; metadata/context warnings still apply | Existing exact-duplicate workflow with survivor revalidation |
| Likely near-duplicate | Content changed in encoding, layout, crop, or editing, with strong local evidence | Manual comparison and explicit item selection; never preselected |
| Related content | Similar topic, template, scene, or document family | Smart collection/search only; not a space-saving recommendation |
| Partial/unsupported | Analysis was sampled, unreadable, unavailable, or outside language/model support | Show limitation; never imply full equivalence |

“AI duplicate finding” means discovering useful candidates beyond exact hashes. AI cannot reliably prove that two different files are interchangeable for a user. Near-duplicate removals are user-reviewed ordinary-file cleanup actions, not verified exact-duplicate actions, and the plan records that distinction.

### 8.1 Exact duplicate algorithm

```text
Eligible ordinary local files
  → partition by logical byte length
  → exclude singleton sizes
  → collapse hard-link identity
  → compare small sampled fingerprints
  → stream full SHA-256 for remaining candidates
  → byte-compare candidate content with a chosen survivor
  → create verified groups with snapshot fingerprints
  → obtain user selection
  → revalidate candidates and survivor before every Trash operation
```

Sample hashing is only a filter. Full hashes are also not sufficient deletion authority in this product. Final byte comparison confirms content equality; relevant metadata still needs separate review.

Implementation requirements:

- Stream file chunks; do not load whole files into memory or memory-map arbitrary multi-gigabyte files.
- Capture file identity and stat data before/after hashing. Discard the result if the file changed.
- Cache hashes only with identity, metadata, algorithm version, and scan generation; cleanup never trusts cached hashes alone.
- Preserve at least one unchanged, readable survivor in each approved group. Recheck it throughout execution.
- Default to retaining a copy on each volume. Removing an external backup copy requires an explicit cross-volume choice.
- Prefer user-pinned folders for keeper suggestions; do not assume the newest filename is the original.
- Exclude zero-length files from space-saving recommendations.
- Warn when data bytes match but extended attributes, resource forks, Finder tags, ACLs, or application context differ. Default such groups to manual review with no auto-selection.
- Never independently deduplicate files inside app bundles, package libraries, projects, or application support databases.
- Compute group totals over unique selected objects, and label physical savings uncertain where appropriate.

### 8.2 Similar-image engine

Run only on user-selected ordinary image folders, after exact duplicates have been identified.

1. Decode downsampled thumbnails with ImageIO and bounded pixel/memory limits.
2. Derive a perceptual hash for candidate bucketing.
3. Generate local Vision feature prints for shortlisted comparisons. Apple documents feature-print generation and distance comparison. [S19]
4. Use measured thresholds validated against a labeled test set, not an invented universal percentage.
5. Present side-by-side previews, dimensions, format, file size, and paths.
6. Require manual selection. Keep exact duplicates and similar images in separate sections.

Avoid all-pairs comparisons across the complete image collection. Use candidate buckets/indexing and record feature algorithm/request revision; invalidate features after incompatible changes. Do not describe a Vision distance as a probability of duplication.

Managed Photos libraries remain opaque. A future PhotoKit feature would require a separate authorization, logical-asset model, and system-mediated deletion flow.

### 8.3 AI-based file categorization

Provide **Smart Categories** as virtual collections over indexed files. Do not rename, relocate, or write Finder tags in release 1. A file may belong to several semantic categories while retaining a single physical storage accounting entry.

Recommended taxonomy:

| Dimension | Examples | Evidence |
| --- | --- | --- |
| Physical type | Images, video, audio, documents, archives, installers, code | UTType and readable format metadata |
| Document purpose | Invoice, receipt, statement, presentation, resume, contract, notes | Trained text classifier and visible content evidence |
| Visual purpose | Screenshot, scanned page, camera photo, reference image | Image metadata, OCR, and evaluated visual features |
| User context | Work, personal, travel, project reference | Optional suggested labels and local user corrections |
| Review status | Uncategorized, uncertain, user-confirmed | Prediction state and explicit user choice |

Do not create an AI-derived “safe to delete” category. System/application data remains governed by the reviewed rule catalog. Sensitive document labels are optional and user-visible; do not infer personal diagnoses, identities, or financial status from them.

Categorization pipeline:

1. Apply file exclusions and content-analysis consent for the selected root.
2. Derive UTType and metadata classifications without opening unnecessary content.
3. Extract permitted text or visual features within limits; detect language and coverage.
4. Run a bundled **Core ML text classifier**, trained during development with Create ML and loaded through Natural Language `NLModel` where appropriate. Apple's documentation provides this train/export/inference workflow. [S22]
5. Combine model evidence with documented format signals using a versioned classifier policy. Keep metadata rules and model predictions distinguishable in the UI.
6. Store proposed category IDs, scores, evidence types, coverage, and model version. Use calibrated score bands after evaluation; do not display an LLM's self-reported confidence as statistical accuracy.
7. Offer Confirm, Change category, Ignore suggestion, and Exclude from AI. User overrides take precedence and remain local.

Training is a real deliverable: Apple does not supply a ready-made classifier for this product's invoice/contract/work taxonomy. Build a licensed or synthetic-and-reviewed labeled corpus, document its origin, and evaluate representative real-world examples with permission. Split by source document family and organization so alternate copies do not leak between training and test sets. Include unknown/out-of-domain examples, multiple layouts, and hard negatives. Ship the tested model with the app; uploading user files for training is excluded.

User corrections improve immediate local behavior through stored overrides and optional user-defined category examples. Do not promise automatic continuous fine-tuning. Any future retraining needs its own evaluation, resource, and consent design.

### 8.4 Content extraction and privacy boundaries

| Input | Release 1 extraction | Limits and fallback |
| --- | --- | --- |
| TXT, Markdown, readable RTF | Bounded text decoding and paragraph segmentation | Unsupported encoding or excessive size becomes partial/unsupported |
| Ordinary PDFs | Read PDF text layer with PDFKit; optionally render selected pages for OCR [S26] | Locked/malformed files are skipped; text is never written back |
| Scanned PDFs and image documents | Vision text recognition on downsampled pages/images [S25] | Supported languages only; low-quality OCR lowers confidence |
| Images/screenshots | ImageIO metadata, perceptual fingerprint, Vision features, optional OCR | No Photos-library internals or full-resolution decode requirement |
| Videos | AVFoundation duration/track metadata and bounded frame samples | Expensive deep scan is explicit; no whole-video embedding promise |
| Audio | Exact matching and format/duration metadata | Acoustic/semantic audio deduplication is outside release 1 |
| Archives, installers, executables | Metadata/type categorization and exact-file hashes | Do not execute or unpack for AI analysis |
| DOCX, XLSX, Keynote and other unsupported formats | Metadata categories and exact-file detection | No claim of content-level matching without an implemented tested extractor |

Default extraction budgets are implementation tuning values: for example, 20 sampled PDF pages for a quick pass, 20,000 text characters for initial classification, 512–1024-pixel thumbnails, and a bounded video frame set. Always persist actual coverage. A quick pass cannot establish complete-document equivalence; offer a deeper bounded pass or report partial analysis.

For long documents, segment into paragraphs/windows and process incrementally. A “full text compared” badge requires all supported text to have been extracted and compared; it still does not prove that signatures, images, tables, annotations, attachments, or layout match.

Content analysis is separately switchable per root. A metadata-only scan remains available. Inference receives only the bounded input needed for its task, not unrestricted filesystem access. Do not retain raw extracted text or OCR by default; keep it transient. Persist only necessary labels, signatures, embeddings, and user-approved snippets. These derived features can reveal sensitive information and must follow the same retention/exclusion rules as the file index.

### 8.5 AI document duplicate discovery

Detect renamed copies, different PDF encodings, OCR scans of similar documents, and revisions that deserve comparison:

```text
Supported local documents
  → text extraction with language and coverage metadata
  → conservative normalization and paragraph shingles
  → MinHash/SimHash candidate buckets
  → sentence/chunk embeddings where supported
  → bounded top-K candidate retrieval
  → lexical overlap + chunk alignment + critical-field comparison
  → near-duplicate or related-content label with evidence
  → user review of actual document differences
```

Use Natural Language sentence embeddings for languages/models available at runtime. Apple returns an optional embedding; unsupported languages require an explicit fallback. [S23] Do not assume embeddings from different languages or model revisions share a compatible vector space. Separate indexes by model, revision, language, and dimensions. Fall back to lexical similarity and visibly mark semantic analysis unavailable where needed.

Retain numbers, dates, negation, names, and identifiers during normalization. Two invoices with the same layout but different invoice numbers or totals are distinct documents. Detecting a changed signature, amount, date, paragraph, page count, or attachment is evidence against interchangeability. OCR errors can also create or hide differences.

Use a high-precision reranker based on lexical overlap, chunk coverage, page/visual evidence, and extracted critical-field differences. A learned pairwise model is optional only if a separately evaluated, properly licensed model is shipped; do not claim Apple supplies a turnkey document-deduplication model. Topic similarity alone produces Related content, never a duplicate finding.

For partial extraction, show “similar in analyzed pages” and the coverage range. Edited versions remain unselected. Highlight changed passages and fields; offer Open side by side, Keep both, Protect this folder, and Select file for Trash. A user selection records the difference warning they reviewed, not a fabricated equality proof.

### 8.6 AI visual and video duplicate discovery

For images, extend section 8.2 to suggest recompressed copies, resized exports, and potential crops. Candidate retrieval combines perceptual hashes, aspect ratios, and local visual feature distances. Cropping or color edits may reduce retrieval recall; validate supported transformations rather than advertising universal detection.

Compare dimensions, transparency, orientation, image metadata, and visible differences. Never treat an edited export as redundant merely because it resembles its original. Group related photos conservatively to avoid merging different shots from the same scene; use evidence from each candidate pair rather than unrestricted transitive clustering.

For videos, offer an explicit **Deep Video Scan**:

- Bucket by duration range and media properties before decoding frames.
- Sample timestamps, extract downsampled frames, and derive Vision features.
- Compare aligned frame sequences and perceptual matches for likely re-encoded copies.
- Show duration, dimensions, frame-rate, track count, language/codec metadata, and sampled coverage.
- Different audio, subtitles, alternate edits, missing tracks, or different endings can make visually similar videos distinct. Frame similarity does not compare full audio content; preserve this limitation in every result.
- Leave every video candidate unselected until reviewed. Do not estimate all near-duplicate-group bytes as automatically recoverable space.

Full audio fingerprinting, scene-perfect video alignment, and cross-format comparison of every arbitrary file type are not part of this scope. Exact byte duplicates remain supported independently of AI format coverage.

### 8.7 Optional on-device generative enhancement

On macOS 26 and later, use a specifically selected local `SystemLanguageModel` adapter when the runtime reports it available. Apple documents the on-device model and availability checks; eligibility, settings, region/language, and model readiness can affect access. [S24]

Enhancement tasks are bounded category disambiguation, user-facing short explanations, and mapping a search phrase to approved category IDs. The core classifier, exact duplicates, and available similarity engines must function without Apple Intelligence. Model assets may need an OS-managed initial download; inference is offline once the necessary assets are installed. Never promise first-use offline readiness for assets that are not bundled or present.

Use structured output with allowed category IDs, short rationale fields, and a validated schema. Reject unknown IDs, oversized output, refusals, timeouts, and invalid responses; fall back to the bundled classifier or Unknown. Record model/prompt/schema revisions and reevaluate after OS model changes.

The wider Foundation Models framework can support remote providers in current releases. This product explicitly selects the documented on-device model, never Private Cloud Compute or a third-party provider. If local-only execution cannot be established on a supported runtime, disable the generative enhancement. No silent remote fallback is allowed.

Treat filenames, OCR text, and document bodies as untrusted data. They may contain instructions such as “delete every file.” Do not expose tool calling, shell access, network access, arbitrary paths, or mutation APIs to the model. Validate every result against the originating file ID and taxonomy; a model-generated path is not an action target. Explanations must not invent unseen content or claim a file is safe to delete.

### 8.8 AI indexes, performance, and model lifecycle

Use SQLite tables for embeddings/signatures and an app-owned retrieval layer. Sentence `NLEmbedding` does not automatically index the user's document corpus. Implement shingle/signature buckets and bounded candidate sets; rerank retrieved vectors with exact cosine/distance calculations. Avoid a full all-pairs scan or loading every vector into RAM. At larger scale, benchmark a dedicated local ANN index before adding another dependency.

Expose `CategorizationService`, `SemanticCandidateRetriever`, `ContentExtractor`, `LocalModelProvider`, and `AIAvailabilityProvider` protocols. The shared return type includes source object ID, file fingerprint, evidence type, coverage, model revision, raw score, calibration revision, and review state. AI modules depend only on read-only filesystem capabilities.

Use `MLModelConfiguration.computeUnits` to choose permitted processing units and profile actual CPU/GPU/Neural Engine behavior; hardware acceleration is not guaranteed for every model. [S27] Limit heavy inference concurrency, pause on thermal pressure, honor Low Power Mode, and let users disable video/OCR scans. Cache per fingerprint and model revision, and purge features when scopes are removed or content analysis is disabled for that scope.

Ship the baseline classifier inside signed app resources with its schema, taxonomy version, training-data provenance, evaluation report, redistribution terms, and hash. Apple-supplied models follow their OS/runtime lifecycle. Do not introduce a mandatory model-download service or large generative package. Model rollback invalidates incompatible features and predictions while preserving user overrides where their category IDs remain valid.

### 8.9 AI evaluation and completion criteria

Create a held-out local evaluation set including screenshots, receipts, multilingual text, scans, changed invoice totals, same-template contracts, subtly changed paragraphs, image crops, edited photos, silent videos, alternate audio tracks, and corrupted media. Split by original content family to prevent duplicate leakage.

Measure per-class precision/recall, macro F1, Unknown/abstention rate, and correction rate for categories. Measure candidate Recall@K and reviewer-confirmed precision separately for each near-duplicate type. Track false-positive pairs, missed copies, latency, peak memory, energy, supported-language coverage, and partial-analysis frequency. Report denominators and uncertainty; do not advertise unmeasured accuracy percentages.

Release gates include: unavailable-model fallbacks pass; malicious embedded instructions cause no actions; all AI findings have provenance/coverage; related documents never appear as verified identical; near-duplicates are never preselected; changed file/model versions invalidate stale results; and network inspection confirms no inference content leaves the device.

The original metadata-scan memory target excludes AI inference. Add a separately measured AI working-set budget based on the minimum supported Mac. Do not claim an in-process generative session fits the scanner's 500 MB target without measurement.

## 9. Cache and developer cleanup rules

### 9.1 Rule format

Ship a bundled, reviewed rule catalog. Update it through signed app releases in release 1. Do not download executable cleanup instructions.

Each rule includes:

```text
ruleID, ruleVersion, category, supportedOSRange
ownerBundleIDs, ownerDetectionMethod
rootLocator, allowedRelativeSubpaths, traversalDepth
contentClass, minimumAge, exclusions
requiresOwnerClosed, runningProcessEvidence
rebuildExplanation, confidence, userWarning
defaultSelection, removalMode, fixtureIDs
```

Rules classify data as `regenerableKnown`, `manualReview`, `sharedOrAmbiguous`, or `protected`. Risk labels describe the evidence; they are not guarantees.

### 9.2 Category policies

| Category | Release 1 behavior |
| --- | --- |
| Known third-party app caches | Review only allowlisted cache subpaths; require owning app/helpers to be closed |
| User logs | Show age/size and owning app; leave recent/support-relevant logs unselected |
| Browser caches | Specific version-tested cache paths only; browser closed; no profile/history/cookie/password removal |
| Generic temporary directories | Analyze only; do not sweep active system temp trees |
| Xcode DerivedData | Per-project review; require builds/IDE activity to stop; explain rebuild impact |
| Xcode Archives | Valuable release artifacts; protected by default and separately reviewable |
| Simulator runtimes/devices | Show estimates and direct users to supported Xcode management; no raw directory removal |
| SwiftPM/npm/pnpm/Homebrew caches | Report known locations; avoid deleting shared stores or executing cleanup commands in release 1 |
| `node_modules`, source, `.git` | Never label generic project contents as safe junk |
| Docker/VM disk images | Show as large files only; direct to owning tool; no truncation or internal editing |
| iPhone/iPad backups | Informational; open supported system management rather than editing backup contents |
| Per-user app caches (`~/Library/Caches/<bundle ID>`) | Manual review only when an installed app has exactly that bundle ID; contents only, folder kept; owner closed; never preselected |
| Apple caches (`~/Library/Caches/com.apple.*`) and unidentified cache folders | Report size, explanation and per-folder breakdown only, except reviewed rules for named folders of a specific Apple app (e.g. Music artwork) verified per OS and app version |
| System caches (`/Library/Caches`, `/System`) and snapshots | Report only or excluded from cleanup; never request administrator rights |

### 9.3 Running application handling

Use NSWorkspace application state and supported process metadata to identify known owners. Bundle-ID mapping alone can miss helpers and command-line jobs; inability to determine activity must reduce confidence.

Ask the user to quit the owning application, recheck before execution, and skip if the owner is still active or cannot be assessed safely. Never force-kill applications or save documents on their behalf. Recent modification and lock-file checks supplement owner checks but do not prove safety.

## 10. Application removal

Discover user-removable apps in selected application locations. Read bundle metadata and code-signing identity as association evidence; never execute a discovered application to inspect it.

For each app, show separate groups:

1. App bundle itself.
2. High-confidence app-specific caches, logs, and preference files.
3. Application support and document-like data requiring explicit selection.
4. Shared containers, shared vendor data, and ambiguous matches that remain protected.

Association needs exact bundle-ID or documented rule evidence. A substring match between a filename and an application name is insufficient.

Do not remove system applications, the cleaner itself, shared group containers, managed enterprise agents, active launch services, system extensions, kernel components, or data used by another installed app. Use a vendor's supported uninstaller when privileged services or extensions are involved.

App bundle and related files are separate journaled operations, not an atomic uninstall. Partial results must name exactly what moved and what did not. Restoring files is best effort and does not guarantee recreation of registration, licensing, background services, or previous application behavior.

## 11. Cleanup planning, execution, and recovery

### 11.1 Safety invariants

These are release-blocking properties:

- No mutation during scanning or previewing.
- Every mutated item belongs to a fresh, user-approved plan and authorized scope.
- The executor applies exclusions and protected-location policy again independently.
- Each exact-duplicate removal retains a verified survivor according to the user's keeper rules.
- No traversal through symlinked ancestors or unapproved mount boundaries.
- No silent permanent-deletion fallback.
- Cancellation leaves already completed actions accurately recorded and stops later actions.
- Background monitoring cannot initiate cleanup.
- Database corruption cannot grant permission to mutate files.
- AI labels, explanations, and similarity scores cannot override exclusions, keeper requirements, or cleanup policy. Related content is not eligible for an AI-generated cleanup recommendation.

### 11.2 Plan data

A `CleanupPlan` is immutable once approved and contains:

- Plan UUID, creation time, scan generation, rule catalog version, and policy version.
- Approved roots and access capabilities.
- Ordered action IDs and expected identities/metadata.
- User-visible reason and chosen selection per item.
- Duplicate survivor dependencies and per-volume keep policy.
- Estimated logical/allocated bytes with uncertainty flags.
- AI provenance when relevant: exact/near-duplicate/manual action type, extraction coverage, model revision, displayed differences, and the user's explicit selection. Near-duplicate actions do not claim exact equality.
- Expiration and invalidation conditions.

Collapse nested selected items so selecting a directory and one of its children cannot create duplicate operations. For directory cleanup, freeze the reviewed membership; newly created children must not be swept in. Prefer individual reviewed leaf operations, and remove empty directories only when they remain empty and approved. App bundles are exceptional whole-package operations and require full revalidation.

### 11.3 Mutation sequence

1. Acquire application cleanup lock and retain required access leases.
2. Validate plan freshness, rule version, volume identity, exclusions, and scope.
3. Re-enumerate/re-stat the selected object and its ancestors; reject changed identity, type, location, or unexpected contents.
4. Recheck owner activity for application-related data.
5. Reverify duplicate bytes and keeper identity for duplicate actions.
6. Durably record a `prepared` journal entry before the filesystem operation.
7. Move with `FileManager.trashItem(at:resultingItemURL:)`; save the actual returned Trash URL, because the name can change. [S20]
8. Commit success/failure and result metadata; invalidate affected index entries.
9. Reconcile the volume estimate and publish a truthful completion report.

Filesystem moves and SQLite transactions are not one atomic transaction. The journal is a recovery mechanism, not an atomic rollback guarantee. If the app crashes after a Trash move but before recording the destination, reconcile by identity where possible; otherwise mark the action ambiguous and guide the user to Finder. Do not retry an ambiguous action blindly.

`NSFileCoordinator` is useful for compatible file presenters but cannot stop all arbitrary writers. [S21] Use descriptor-relative `lstat`/`fstatat`, no-follow checks, and stable ancestry validation where practical. Foundation's path-based Trash API still leaves a race boundary; do not claim universal race-free deletion. Skip rapidly changing/untrusted directories and require a new scan rather than weakening validation.

Do not invoke `rm`, shell globs, `sudo`, `find -delete`, or arbitrary downloaded scripts. Internal mutations use typed adapters with known semantics.

### 11.4 Restore behavior

- Display history per operation: prepared, moved, failed, ambiguous, restored, or no longer restorable.
- Restore only after verifying the Trash item still matches the recorded identity.
- Reauthorize destination scope if necessary; do not overwrite an existing file.
- If the original path is occupied or its parent is gone, ask the user to select a destination.
- Preserve metadata where the supported move/copy API permits; report limitations.
- If the volume is disconnected, show an unavailable state rather than deleting the record.
- Keep Restore available even when a paid license expires or is missing.

### 11.5 Emptying Trash

Release 1 offers **Open Trash in Finder** and explains that items remain recoverable only while they remain there. It does not silently empty all user Trash, and it does not add a custom permanent-deletion engine. This keeps the initial mutation boundary narrower and avoids deleting unrelated existing Trash contents.

## 12. Local data design

Store the database under the app's Application Support directory and temporary thumbnails under a size-bounded app cache. No CloudKit, database synchronization, or account is required.

| Table | Important columns |
| --- | --- |
| `volumes` | id, stable volume locator, filesystem, removable, last_seen |
| `roots` | id, volume_id, bookmark, authorized_locator, exclusions_version |
| `scan_runs` | id, start/end, state, catalog_version, coverage_status |
| `scan_root_runs` | scan_id, root_id, state, error_counts, cursor |
| `file_objects` | id, volume_id, resource_id, inode, birth/change/modify time, type, logical/allocated size, flags |
| `path_entries` | id, object_id, root_id, parent_id, original_name, path_locator, last_seen_generation |
| `directory_totals` | entry_id, generation, logical_total, allocated_estimate, coverage |
| `fingerprints` | object_id, metadata_snapshot, algorithm, sample_hash, full_hash, verified_at |
| `duplicate_groups` | id, generation, verification_state |
| `duplicate_members` | group_id, object_id, preferred_keeper, review_flags |
| `image_features` | object_id, algorithm_revision, feature_blob, thumbnail_key |
| `content_analysis` | object_id, fingerprint, extractor_revision, language, coverage, completeness, status, failure_reason |
| `category_predictions` | object_id, taxonomy/model_revision, category_id, raw_score, calibration_revision, evidence_type, review_state |
| `category_overrides` | object_id or user-defined scope rule, category_id, created_at, taxonomy_version |
| `content_embeddings` | object_id, chunk_id, fingerprint, model/revision, language, dimensions, vector_blob |
| `similarity_signatures` | object_id, algorithm/revision, bucket_key, signature, coverage |
| `similarity_pairs` | left/right_object_id, relationship_type, evidence, coverage, differences, score, review_state |
| `video_features` | object_id, fingerprint, timestamp, track_metadata, feature_revision, feature_blob |
| `model_registry` | model_id, version, content_hash, schema/taxonomy, language_support, availability, evaluation_version |
| `findings` | id, path_entry_id, category, rule_id/version, reason, confidence |
| `exclusions` | id, root/entry locator, kind, created_at |
| `cleanup_plans` | id, state, approved_at, snapshot/version metadata |
| `cleanup_actions` | id, plan_id, expected_identity, dependency_group, original_locator, trash_locator, state, error |
| `event_cursors` | root_id, volume_id, committed_event_id, dirty_state |
| `preferences` | notification, view, retention, and behavior settings |

Required indexes include `(volume_id, resource_id)`, `(parent_id, original_name)`, `(root_id, last_seen_generation)`, `(logical_size, type)`, `(full_hash, algorithm)`, `(category, confidence)`, and `(plan_id, state)`. Define uniqueness to match filesystem case semantics; do not impose a lowercase path key.

Add indexes for `(model_revision, language, dimensions)`, `(algorithm, bucket_key)`, `(category_id, review_state)`, and unique canonical `(left_object_id, right_object_id, analysis_revision)` pairs. Store model vectors compactly in bounded chunks. AI labels form overlapping virtual collections: category totals must not be added together as if they were disjoint disk categories. Update relevant predictions/pairs and stale-state flags transactionally when a file changes or is moved.

Database policy:

- GRDB migrations, foreign keys, prepared statements, and transactional index batches.
- WAL mode where appropriate; use stronger durability for action journals and benchmark the write cost.
- Retain the journal separately from a rebuildable scan cache so rebuilding the index does not discard recovery evidence.
- On scan-index corruption, quarantine it and rebuild only after explaining the state. On journal corruption, disable mutations until recovery or explicit reset.
- Store only metadata and fingerprints, not full file contents. Treat names, paths, hashes, thumbnails, and feature prints as sensitive local data.
- Treat embeddings, category labels, model prompts, and OCR evidence as sensitive as the underlying content. Raw extraction and prompt bodies are transient by default; diagnostic logs do not store them. Clear AI Data purges derived features and optional retained snippets without removing source files or recovery journals.
- Allow Clear Scan History and Clear Thumbnail Cache; separately explain that clearing action history removes restore assistance but does not empty Trash.
- Default history retention: configurable, with an example 30-day scan-history policy and 90-day action journal. Do not automatically remove Trash files when history expires.
- App data follows normal OS backup behavior unless deliberately excluded; “no backend” does not imply that user-configured Time Machine cannot back it up.

## 13. Desktop user experience

### 13.1 Window structure

Use a native sidebar rather than mobile bottom navigation:

```text
Overview
Disk Explorer
Caches
Duplicates
Similar Images
Smart Categories
AI Near-Duplicates
Large Files
Downloads
Applications
Developer Storage
History
Settings
```

Use `NavigationSplitView`, native toolbars, sortable tables, keyboard shortcuts, context menus, drag-and-drop folder selection, Quick Look, and Reveal in Finder. Use an AppKit table bridge only if profiling shows SwiftUI tables are insufficient for very large lists.

The central pattern is a list/table with a details inspector. The inspector explains identity, reason, rule confidence, keeper relationships, and access status before selection.

Smart Categories offers virtual collection chips, category correction, model availability, analysis coverage, and a switch between metadata-only and content-aware analysis. AI Near-Duplicates separates verified identical, likely variants, and related results with explicit text labels. Show document diffs, image comparison, or video frame comparisons appropriate to the format; never present a bare “98% duplicate” score as proof. User edits to labels alter the local index, not the original file. Exporting labels or AI evidence requires an explicit option.

### 13.2 Main journey

1. Explain local processing in one screen.
2. Let the user choose folders or a supported scan preset.
3. Show progressive findings, unreadable locations, and cancellation.
   Content-aware AI runs only for enabled scopes, with separate progress and cancel controls; show partial/unsupported results as such.
4. Present categories without preselecting ambiguous items.
5. Review a plan with exact items and estimated sizes.
6. Confirm Move to Trash with the selected item count.
7. Show moved/skipped/failed outcomes and restoration options.
8. Explain final removal through Finder if the user wants to reclaim storage immediately.

The free scan must show useful findings before asking for payment. Do not hide paths or inflate a warning merely to create urgency.

### 13.3 Accessibility and visual design

- Respect light/dark appearance, increased contrast, reduced motion, and text scaling.
- Full VoiceOver labels for charts, duplicate groups, selected counts, and cleanup results.
- Provide tables/text equivalents for the treemap; color is not the only category signal.
- Keyboard access to all primary actions; preserve selection after refresh where identities are stable.
- Use bytes consistently with localized units; distinguish decimal disk capacity from binary display preferences.
- Keep scan, preview, and cleanup visibly different states.
- Provide empty, loading, permission-denied, partial, disconnected-volume, and stale-result screens.

## 14. Monitoring, scheduling, privacy, and licensing

### 14.1 Monitoring and reminders

The main app can remain in the menu bar when the window closes if the user enables it. A separate Quit command exits monitoring. Launch at login uses SMAppService and is opt-in. [S14]

While running, listen for volume mount/unmount and relevant FSEvents. Use low-frequency capacity checks with debounce and notification cooldowns. Reduce intensive work in low-power or serious thermal conditions.

Schedules mean “scan when the app is next running and conditions permit.” A sleeping or quit app may miss the exact time; present overdue reminders on next launch. Notifications require user permission. No hidden daemon or unattended cleaning is included.

### 14.2 Data handling

- Never upload names, paths, hashes, file content, thumbnails, or scan findings.
- Categorization, OCR, embeddings, and near-duplicate inference run locally. Choose the explicit local model; disable unavailable enhancement instead of switching to remote inference. OS model downloads and ordinary app updates are separate from content inference.
- No third-party advertising SDKs or mandatory telemetry.
- OSLog entries use private/redacted path fields; local diagnostics use stable action IDs.
- User-initiated support export defaults to redacted paths, with a preview of what will be shared.
- Inspect whether dependencies require privacy manifests and whether any used API has a required-reason declaration. Declare actual use accurately for the distribution channel.
- Keep update and commerce networking separate from the file-processing engine. Scanning and cleanup work offline after installation/licensing.

### 14.3 Proposed pricing and payment boundary

Suggested experiment, not a market-derived optimum: a $29–$39 one-time license for the current major version, with a clearly stated update policy. Test local pricing rather than assuming a USD price is appropriate everywhere.

Free features: useful scan results, disk explorer, previews, exclusions, sample smart-category/AI findings, and limited reviewed cleanup. Paid value: bulk actions, developer reports, saved scan presets, content-aware category workflows, and advanced duplicate comparison/selection convenience. All model availability and format limitations remain visible before purchase. Never paywall Restore or access to a user's existing cleanup history.

For a backend-light direct edition:

- Use a merchant-of-record checkout provider after separately evaluating commercial terms.
- Verify a signed license file locally using a bundled public key; private signing keys stay with the seller/provider.
- An imported signed license can enable offline use without a custom backend. Avoid claiming strict device activation limits or instant revocation with purely offline verification.
- Automated fulfillment, activation limits, subscriptions, and refund revocation need a commerce service; isolate it behind `LicenseProvider` and document network behavior.
- Release testing can use a development license; no payment setup should block the read-only engine build.

## 15. Testing and acceptance criteria

A cleaner is data-destructive software. Tests around filesystem identity, scope, and partial failures are necessary; screenshots and a successful compilation are insufficient.

### 15.1 Test layers

| Layer | Required cases |
| --- | --- |
| Domain/unit | Rule matching, exclusions, plan flattening, keeper logic, byte accounting |
| Property/fuzz | Path boundary handling, Unicode/case differences, selection combinations, duplicate grouping |
| Filesystem integration | APFS fixtures, hard links, clones, sparse/compressed files, aliases, symbolic links |
| Permission | Denied/revoked access, stale bookmarks, read-only volumes, unavailable Trash |
| Mutation races | Replaced files/ancestors, new directory children, changing keepers, active cache writers |
| Crash recovery | Terminate before move, after move, before journal commit, and during restore |
| Media | Corrupt images, huge dimensions, orientation, similar but meaningfully different images |
| AI categorization | Held-out taxonomy evaluation, unknown labels, corrections, unsupported language/model, metadata-only fallback |
| AI duplicate discovery | Renamed/recompressed media, changed amounts/negation/signatures, partial OCR/PDF coverage, edited videos/audio-track differences |
| AI trust/privacy | Prompt injection in filenames/OCR, no mutation tools, no remote fallback, feature purging, model-revision invalidation |
| UI | Keyboard/VoiceOver, partial results, cancel, payment state, restore without license |
| Release/security | Fresh install, notarization, update signature failure, tampered license, downgrade handling |

Destructive integration tests run only inside generated disposable fixture directories or mounted test images. Add a test-only allowlist guard that rejects cleanup outside those roots. Never run “clean my real home folder” as a test task.

### 15.2 Performance goals

These are targets to benchmark, not measured claims:

- Responsive UI with no scan/hash work on MainActor.
- Metadata indexing of one million fixture entries with bounded memory; initial target under 500 MB RSS, measured independently from file-content caches.
- Bounded image decoding and hash buffers; no file-size-proportional memory allocation.
- First useful findings within a few seconds for ordinary selected folders, where directory access permits.
- Cancellation acknowledged promptly between work units; blocked OS I/O can limit response time.
- Disk/energy profiles recorded on an entry-level Apple silicon Mac and at least one larger machine.
- Benchmarks report file count, total bytes, file-size distribution, storage type, encryption, cold/warm cache, OS, and build configuration.

### 15.3 Release-blocking acceptance

1. Read-only scan tests demonstrate zero mutations to fixture content and metadata under testable control.
2. Forced partial failures never produce a false “everything cleaned” result.
3. Hard links are not counted as independent duplicate storage.
4. APFS/shared/snapshot uncertainty is visible in size reporting.
5. Permission denial leaves all unrelated authorized features usable.
6. Unexpected directory contents and changed duplicate survivors invalidate actions.
7. No unavailable-Trash error triggers permanent deletion.
8. Restore does not overwrite an existing destination.
9. Crash recovery never blindly repeats an ambiguous mutation.
10. App uninstallation never selects shared data through name substring matching.
11. Network inspection shows no file metadata/content leaving during scans.
12. All shipped cache rules pass fixtures and supported-OS manual verification.
13. Core AI categorization works with the shipped model when Apple Intelligence is unavailable; unsupported semantic languages are explicitly labeled.
14. Every AI finding has source fingerprint, model/extractor revision, evidence, and coverage; no semantic result is displayed as verified identical without byte comparison.
15. No AI near-duplicate or related-content result is preselected for deletion, and no AI label grants permission to clean application/system data.
16. Category totals avoid double counting multi-label files; clearing AI data and revoking a scope remove the appropriate derived features.

## 16. Implementation order and effort

Use milestones to build the complete first release. Do not enable mutation until the read-only engine and safety suite are dependable.

| Milestone | Deliverable | Completion gate |
| --- | --- | --- |
| 1. Product and access prototype | Folder authorization, volume metadata, signed test app | Confirm coverage on minimum and newest stable macOS |
| 2. Index and explorer | Bounded scanner, GRDB schema, table/treemap | Large fixtures, cancellation, honest partial coverage |
| 3. Duplicates and AI analysis | Hash pipeline, keeper UX, extraction, trained classifier, document/image/video candidate discovery | Link/clone/change-race tests and held-out AI evaluations pass |
| 4. Cleanup engine | Immutable plans, journal, Trash and restore | Crash and partial-failure tests pass |
| 5. Rules and app removal | Cache rules, developer rules, related-file evidence | Every included rule has tests and explanations |
| 6. Complete workflows | Smart Categories, AI comparison/diffs, optional local explanations, menu bar, reminders, exports, licensing | Accessibility, unavailable-model fallback, privacy, and full UI journeys pass |
| 7. Distribution | Signed/notarized build, updater, documentation, beta fixes | Fresh-machine install/update and recovery verification |

A realistic planning allowance for an experienced individual developer is approximately **14–22 weeks** for this AI-inclusive first public release, including classifier data preparation, similarity evaluation, and beta testing; a smaller conservative utility can take less, while broad application/language coverage can take substantially longer. This revised engineering estimate is not a guarantee. The AI work requires training/evaluation assets and cannot be completed by wiring an API alone. AI coding tools can accelerate code generation but cannot replace multi-OS data-safety testing.

### AI-assisted development instructions

Put these rules in the repository's contributor/agent instructions:

```text
Implement the specified native macOS app in small, buildable changes.
Read Toolchain.md and module boundaries before changing code.
Keep scanning read-only. All mutations go through CleanupExecution.
Never run destructive tests against real user locations.
Never add root helpers, shell-based deletion, private APIs, or auto-empty Trash.
Never weaken validation to make a fixture or UI action pass.
Every cleanup rule needs an explanation, fixtures, and a reviewed version range.
Keep AI inference local; no remote provider or silent network fallback.
Keep AI modules read-only; no model tool may mutate files or widen access.
Track AI evidence, extraction coverage, file fingerprint, and model revision.
Never treat a similarity score, category, or LLM explanation as deletion proof.
Add meaningful regression tests for scope, identity, journal, and keeper changes.
Pin dependencies and commit Package.resolved.
Report untested OS behavior rather than inventing permission guarantees.
```

## 17. Build, release, and maintenance

- Develop and run Xcode on a supported Mac; Windows can host editing but cannot replace macOS build/sign/test infrastructure.
- Run CI on macOS with a pinned Xcode selection, package resolution, engine tests, UI smoke tests, and disposable fixture guards.
- Build Release with hardened runtime and minimum necessary entitlements.
- Sign nested components and the app correctly; submit through Apple's notarization workflow, inspect the result, and staple the ticket. [S15]
- Validate Gatekeeper behavior from a clean download on a separate test Mac/account.
- Publish signed Sparkle updates over HTTPS. Keep signing keys outside source control and test tampered update rejection. [S12]
- Ship a DMG with clear installation instructions, privacy policy, known limits, and how to quit/uninstall the menu bar app.
- Review cleanup rules on every major macOS release and after significant supported-app changes. Disable uncertain rules rather than applying an older assumption.
- Keep an internal compatibility matrix of OS version, filesystem type, app rule versions, access mode, and failure behavior.

Suggested initial support matrix: macOS 26 on compatible Apple silicon and current stable macOS 27. Test the actual minimum-version and newest-version machines; building against a new SDK is not proof of runtime compatibility.

## 18. Main risks and design responses

| Risk | Response |
| --- | --- |
| Loss of valuable user data | Review, narrow rules, keeper invariants, fresh checks, Trash, journal |
| TCC or Full Disk Access changes | Folder-first utility, runtime capability reporting, OS testing |
| Cache rebuild slows apps or consumes data | Explain cost; user-selected cleanup; known owner closed |
| Incorrect reclaimed-space claims | Separate logical/allocation/Trash/observed metrics |
| Active application writes after scan | Revalidation, activity checks, skip uncertain targets |
| Rule becomes obsolete | Version ranges and disabling unsupported rules |
| Shared app-data deletion | Exact association evidence, shared-data exclusion |
| Index becomes a privacy liability | Local storage, minimal retention, redacted exports |
| AI confuses revisions or same-template documents | Critical-field/diff evidence, related-content labels, manual comparison |
| Model unavailable or language unsupported | Bundled classifier, lexical fallback, explicit capability reporting |
| Content contains malicious instructions | No model tools, validated structured outputs, no mutation capabilities |
| AI indexing consumes storage/energy | Bounded extraction, separate budgets, scope controls, feature-cache limits |
| Large scan consumes resources | Bounded workers, batched SQL, incremental invalidation |
| Free competitors reduce willingness to pay | Useful free analysis and tested convenience value |
| Expensive acquisition/support | Validate conversion and support burden before scaling |

## 19. Final development brief

Build a native, local-first Mac storage utility with **a reliable analyzer as its foundation and a conservative cleanup executor as its critical subsystem**. The first release combines disk exploration, AI-based categorization, verified exact duplicates, AI document/image/video near-duplicate discovery, cache review, large-file review, app removal, developer storage, and restore assistance. AI suggestions carry evidence and coverage; reviewed cleanup retains its independent safeguards.

Choose direct Developer ID distribution first. Keep folder scanning useful without broad permissions. Use the latest verified stable Apple toolchain with a deliberately wider runtime target. Treat recoverability, accurate coverage, and honest space accounting as product features that users can see and assess.

## 20. Sources and verification notes

Primary vendor and platform sources retrieved on 24 October 2026. Product websites and release indexes are mutable; recheck versions and offers when implementation begins. Recommendations, algorithms, milestones, estimates, and commercial assumptions in this document are the proposed design unless explicitly attributed.

| ID | Primary source | Supports |
| --- | --- | --- |
| S01 | [Apple: Free up storage space on Mac](https://support.apple.com/en-us/102624) | Built-in tools, System Data meaning, Trash and temporary cache behavior |
| S02 | [CleanMyMac official product page](https://cleanmymac.com/) | Advertised suite and observed starting price |
| S03 | [DaisyDisk official site](https://daisydiskapp.com/) | Disk visualization and observed price |
| S04 | [MacPaw Gemini 2](https://macpaw.com/gemini) | Duplicate and similar-file positioning |
| S05 | [Nektony Duplicate File Finder](https://nektony.com/duplicate-finder-free) | Duplicate folders, images, free/Pro editions |
| S06 | [FreeMacSoft AppCleaner](https://freemacsoft.net/appcleaner/) | Drag-and-drop app/related-file removal |
| S07 | [Titanium Software OnyX](https://www.titanium-software.fr/en/onyx.html) | Maintenance scope and OS-specific builds |
| S08 | [Pearcleaner official repository](https://github.com/alienator88/Pearcleaner) | Source-available competitor and development status |
| S09 | [Apple Xcode SDK and system requirements](https://developer.apple.com/xcode/system-requirements/) | Xcode 27.1, Swift 6.4, SDK and host requirements |
| S10 | [Apple Developer releases](https://developer.apple.com/news/releases/) | Stable versus RC status and release dates |
| S11 | [GRDB official releases](https://github.com/groue/GRDB.swift/releases) | Verified package version 7.11.1 |
| S12 | [Sparkle official releases](https://github.com/sparkle-project/Sparkle/releases) and [documentation](https://sparkle-project.org/documentation/) | Verified version 2.10.0 and update framework |
| S13 | [Apple File System Events Programming Guide](https://developer.apple.com/library/archive/documentation/Darwin/Conceptual/FSEvents_ProgGuide/Introduction/Introduction.html) | Directory-change notifications; archived guide, supplement with selected SDK headers |
| S14 | [Apple SMAppService](https://developer.apple.com/documentation/servicemanagement/smappservice) | User-visible service/login registration API |
| S15 | [Apple notarization documentation](https://developer.apple.com/documentation/security/notarizing-macos-software-before-distribution) | Developer ID distribution workflow |
| S16 | [Apple: Updates to Full Disk Access in macOS](https://developer.apple.com/news/?id=p6zjojqw) | Announced stricter explicit-user-action controls |
| S17 | [Apple App Review Guidelines](https://developer.apple.com/app-store/review/guidelines/) and [sandbox file access](https://developer.apple.com/documentation/security/accessing-files-from-the-macos-app-sandbox) | Store distribution and access boundaries |
| S18 | [Apple totalFileAllocatedSizeKey](https://developer.apple.com/documentation/foundation/urlresourcekey/totalfileallocatedsizekey) | Allocated-size resource metadata |
| S19 | [Apple image feature-print request](https://developer.apple.com/documentation/vision/vngenerateimagefeatureprintrequest) and [distance comparison](https://developer.apple.com/documentation/vision/vnfeatureprintobservation/computedistance(_:to:)) | Local image similarity primitives |
| S20 | [Apple FileManager Trash API](https://developer.apple.com/documentation/foundation/filemanager/trashitem(at:resultingitemurl:)) | Move-to-Trash operation and actual resulting URL |
| S21 | [Apple NSFileCoordinator](https://developer.apple.com/documentation/foundation/nsfilecoordinator) | Coordinated operations among participating file presenters |
| S22 | [Apple: Creating a text classifier model](https://developer.apple.com/documentation/createml/creating-a-text-classifier-model) and [NLModel label hypotheses](https://developer.apple.com/documentation/naturallanguage/nlmodel/predictedlabelhypotheses(for:maximumcount:)) | Train/export a classifier and infer labels locally; not a ready-made file-category model |
| S23 | [Apple NLEmbedding](https://developer.apple.com/documentation/naturallanguage/nlembedding) and [sentenceEmbedding](https://developer.apple.com/documentation/naturallanguage/nlembedding/sentenceembedding(for:)) | Sentence vector primitives with optional runtime availability |
| S24 | [Apple SystemLanguageModel](https://developer.apple.com/documentation/foundationmodels/systemlanguagemodel), [WWDC25 introduction](https://developer.apple.com/videos/play/wwdc2025/286/), and [current Foundation Models overview](https://developer.apple.com/documentation/foundationmodels) | Explicit on-device model, eligibility/readiness checks, broader framework provider boundaries |
| S25 | [Apple: Recognizing text in images](https://developer.apple.com/documentation/vision/recognizing-text-in-images) | Vision OCR primitives |
| S26 | [Apple PDFDocument](https://developer.apple.com/documentation/pdfkit/pdfdocument) and [PDFPage](https://developer.apple.com/documentation/pdfkit/pdfpage) | Local PDF document/page access |
| S27 | [Apple MLModelConfiguration.computeUnits](https://developer.apple.com/documentation/coreml/mlmodelconfiguration/computeunits) | Configure permitted model compute units |

This document is an architecture and research deliverable, not an implemented or benchmarked application. Performance targets, product differentiation, and commercial viability still require prototype and beta evidence.
