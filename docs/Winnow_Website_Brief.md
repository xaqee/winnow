# Winnow on xaqee.com: website brief

This brief covers everything needed to build the Winnow pages on xaqee.com: page structure, copy you can use as is,
assets, SEO, legal text, and a launch checklist. Every product claim here is true of the app as built. Copy that isn't
decided yet is marked **[TBD: …]**; fill those in before going live.

## 1. Product at a glance

| Item | Value |
| --- | --- |
| Product name | **Winnow** (always one word, capital W) |
| App Store title | **Winnow: Disk Space Cleanup** (26 of 30 characters) |
| Tagline | **Free up space. Keep what matters.** |
| One-line description | A Mac app that shows what fills your storage, explains it in plain language, and moves only what you approve to Trash. |
| Publisher | Xaqee Private Limited |
| Credit line | Winnow is an open-source project by Xaqee. |
| License | Apache License 2.0 |
| Source code | https://github.com/xaqee/winnow |
| Product page | https://xaqee.com/winnow |
| Bundle ID | `com.xaqee.winnow` |
| Platform | macOS 26 or later, Apple silicon only |
| Language | English (more languages are not available yet) |
| Price | **[TBD: free / paid, and the price]** |
| Distribution | Direct download: a notarized disk image (`Winnow-<version>.dmg`) on GitHub Releases. The App Sandbox is off, so the Mac App Store isn't possible without turning it back on. **[TBD: confirm, and whether xaqee.com hosts a copy]** |
| Version at launch | 1.0.0 |
| Release date | **[TBD]** |

## 2. URLs the app and the App Store rely on

The app has these links built in. Once a version ships, it can't change them, so **these URLs must keep working for
as long as any copy of Winnow is in use.** Never remove them or let them redirect somewhere unrelated.

| URL | Used by | Must contain |
| --- | --- | --- |
| `https://xaqee.com/winnow` | The app's About window ("Support"), Help › Contact Support, and the Contact section of the in-app privacy policy | The product page, **including the Support section** (section 4.12). A support visitor arriving here must find help within one scroll or one click. |
| `https://github.com/xaqee/winnow` | The app's About window ("Source Code") | The public repository. **Make the repository public before launch.** |
| `https://xaqee.com/winnow/privacy` (suggested) | App Store Connect, the "Privacy Policy URL" field (required) | The privacy policy (section 6). |
| `https://xaqee.com/winnow` | App Store Connect, the "Support URL" field (required) and "Marketing URL" field (optional) | Same as above. |

The app has no direct support email or chat; it sends people to this page. Put the contact details here.

## 3. Voice and claims

Winnow is calm and honest, the opposite of a scare-tactic "cleaner". The app explains rather than alarms, and the
website should sound the same way.

**Tone:** plain words, short sentences, no exclamation marks, no fear. Say what the app does, then what it doesn't.

### Say

- Shows what fills your Mac and explains it in plain language.
- Scanning only reads. Nothing changes without your approval.
- Files go to Trash, so you can put them back. You empty Trash when you choose.
- Scans and AI run on your Mac. Nothing is uploaded.
- Suggestions, not verdicts: categories and similarity scores help you review, and you decide what goes.
- No Full Disk Access needed.
- Open source under the Apache License 2.0.

### Don't say (it isn't true, or it's a promise the app doesn't make)

| Don't say | Why |
| --- | --- |
| "Speeds up your Mac", "boosts performance", "optimizes" | Winnow frees storage. It doesn't tune performance. |
| "Removes junk", "your Mac is full of junk" | The app deliberately never calls anything junk. Space outside a scan is labeled, not judged. |
| "Deletes files", "permanently erases" | It moves files to Trash and never empties Trash. |
| "AI cleans your Mac", "AI decides what to delete" | AI only labels and explains. A label or similarity score never makes a file removable. |
| "Removes viruses or malware", "protects your Mac" | Winnow has no security features. |
| "Frees X GB guaranteed" | Results depend entirely on the Mac. |
| "Works on Intel Macs" | Apple silicon only. |
| "Mac Cleaner", or "Mac" used as part of the name | Apple's trademark guidelines allow "Winnow for Mac", not "Mac" inside the product name. |
| "Cleans system files", "frees purgeable space" | Winnow explains storage that macOS manages (purgeable space, local snapshots) and links to the right place, but never cleans it. |
| "Supports [any language besides English]" | English only for now. |

## 4. Product page: `xaqee.com/winnow`

A single long page with anchor links. The suggested order is below; each section has its purpose, the copy, and
layout notes.

### 4.1 Navigation (sticky)

Links: Features (`#features`) · How it works (`#how`) · Privacy (`#privacy`) · FAQ (`#faq`) · Support (`#support`)
· primary button **[TBD: "Download" or the Mac App Store badge]**.

### 4.2 Hero

- **Eyebrow:** For Mac
- **H1:** Winnow
- **Tagline (large):** Free up space. Keep what matters.
- **Supporting line:** See what fills your Mac, understand it in plain language, and choose what goes. Scanning only
  reads, and files you remove go to Trash, so you can put them back.
- **Primary call to action:** **[TBD]** Use Apple's official "Download on the Mac App Store" badge (section 7.4) once
  the listing is live, or a "Download for Mac" button that links to the notarized disk image.
- **Secondary call to action:** View the source on GitHub → `https://github.com/xaqee/winnow`
- **Small print under the buttons:** macOS 26 or later · Apple silicon · Open source **[add "· Free" only if it is]**
- **Visual:** the app icon (section 7.1) above or beside the Overview screenshot (`05-overview.png`), shown in a soft
  window frame. On mobile, stack: icon, H1, tagline, buttons, then the screenshot.

### 4.3 Three promises

Three columns on desktop, stacked on mobile. These are the same three promises the app shows on first launch, so
the website and the app say exactly the same thing.

| Icon (SF Symbol for reference) | Title | Text |
| --- | --- | --- |
| lock | **Private by design** | Scans and AI run on this Mac. Nothing is uploaded. |
| shield | **You stay in charge** | Scanning only reads. Nothing changes without your approval. |
| arrow.uturn.backward | **Easy to undo** | Files go to Trash, so you can put them back. |

On the web, use an open icon set with a similar style (for example Lucide or Phosphor) instead of copying SF Symbols
images; Apple's license limits SF Symbols to mock-ups of Apple-platform software.

### 4.4 How it works (`#how`)

Four numbered steps in a horizontal timeline on desktop, vertical on mobile.

1. **Choose what to scan.** Pick Desktop, Documents, Downloads, Pictures, Movies, Music, or any folder or drive. macOS
   asks for permission the usual way. No Full Disk Access needed.
2. **Winnow reads, never changes.** A scan measures sizes, finds identical copies and look-alikes, and sorts files
   into categories, all on your Mac.
3. **Review with plain explanations.** Each finding says what it is, why it is there, and what happens if it goes.
   Nothing is selected for you where judgment is needed.
4. **Approve a plan. Undo any time.** Approved items move to Trash, each step recorded in History. Restore anything
   still in Trash. You empty Trash when you choose.

### 4.5 Features (`#features`)

A grid of cards (3 columns on desktop, 1 on mobile). Each card has a title, two or three sentences, and a
screenshot that opens larger on click.

| Feature | Copy | Screenshot |
| --- | --- | --- |
| **Overview** | Free space now, what is in your plan, and an estimate of free space once Trash is emptied. A recommended next step, and plain explanations of storage macOS manages on its own. | `05-overview.png` |
| **Disk Explorer** | What fills your Mac, folder by folder. A treemap with the same values as a sortable list, explanations for each item, and Reveal in Finder. | `06-explorer.png` |
| **Identical Copies** | Verified byte for byte, not guessed from names. You choose which copy stays, and one copy always does. Whole folders of copies are offered as pairs, never preselected. | `08-duplicates.png` |
| **Similar Files** | Look-alike pictures, documents (including Word, Excel, PowerPoint and OpenDocument) and videos, compared side by side. Labeled as a likely copy, edited version or related, never selected for you. | `09-similar.png` |
| **Smart Categories** | Screenshots, receipts, scans, camera photos, work documents, installers, archives and videos, with the evidence for every label. Search in your own words, like "receipts from 2024". Labels never make a file removable. | `11-categories.png`, `12a-categories-phrase.png` |
| **Caches** | App caches that apps rebuild when needed, each with an explanation of what rebuilding costs. The app that owns a cache must be closed first. | `13-caches.png` |
| **Large Files** | Big files you may have forgotten, plus old installers and archives in Downloads. Rules for size and age you can change. | `15-large.png` |
| **Applications** | Remove third-party apps together with the caches, logs and settings they keep. Apple apps, and apps that need their own uninstaller, are never removed. | `15c-apps.png` |
| **Developer** | Project build folders (node_modules, .build, Pods, target, Gradle output, DerivedData, .venv and more) and tool caches, matched by reviewed rules and checked again right before anything moves. Archives and simulators are protected. | `15a-developer.png` |
| **History** | Every cleanup is recorded. Restore anything still in Trash. Restoring never overwrites a file. | `19-history.png`, `20-history-restored.png` |

**Smaller extras** (a single row of chips or a short list): Light and dark appearance · Optional menu bar item ·
Low-space alerts and scan reminders · Free-space trend over 30 days, 90 days or a year · Export findings as CSV or JSON
· Keyboard shortcuts · Saved results reopen at launch and refresh only what changed.

### 4.6 "What Winnow never does"

This is a key trust section, and it sets Winnow apart. Two columns of short lines with a "no" icon.

- Never deletes a file permanently. Everything goes to Trash.
- Never empties your Trash.
- Never asks for administrator rights or Full Disk Access.
- Never opens Mail, Messages or Safari data, app containers, or your Photos and Music libraries.
- Never uploads your files, names or results.
- Never removes Apple apps, or apps that need their own uninstaller.
- Never treats an AI label or a similarity score as a reason to delete.
- Never cleans storage macOS manages itself. It explains it and shows you where to manage it.
- Never scans or cleans folders you exclude.

### 4.7 On-device intelligence

- **Heading:** Smart, and still private
- **Copy:** Winnow reads the text in your documents, recognizes text in screenshots and scanned pages, and compares
  pictures and videos, all on your Mac using Apple's built-in frameworks. With Apple Intelligence turned on in
  Settings, Winnow can also understand searches written in your own words and explain why a file got its label. The model runs on your Mac, can't open or change files, and every answer is checked before you see it. It
  is off until you turn it on.
- **Small print:** Apple Intelligence is optional and needs a Mac and macOS version that support it. Without it,
  search still works using Winnow's own rules.

### 4.8 Privacy summary (`#privacy`)

- **Heading:** Your files stay yours
- **Copy:** Winnow doesn't collect, share or sell any information about you. It has no accounts, analytics or
  advertising, and it sends nothing over the internet. Everything it reads and keeps stays on your Mac.
- **Link:** Read the privacy policy → `/winnow/privacy`
- **Optional badge:** "Data Not Collected", matching the App Store privacy label (section 9).

### 4.9 For developers

A short band, aimed at people who write code:

- **Heading:** Built for people who build
- **Copy:** Winnow finds the build folders and caches development leaves behind (node_modules, Swift .build,
  CocoaPods, Rust target, Gradle output, Xcode DerivedData, Python .venv) and explains what each costs to rebuild.
  Xcode archives, simulators and shared package stores are protected. Every rule is versioned and documented.
- **Link:** See the rule catalog on GitHub →
  `https://github.com/xaqee/winnow/blob/main/Documentation/RuleCatalog.md`

### 4.10 Open source

- **Heading:** Open source, in the open
- **Copy:** Winnow is an open-source project by Xaqee. The full source is on GitHub under the Apache License 2.0, so
  you can read exactly what it does before you let it near your files.
- **Buttons:** View on GitHub · Read the license (`https://github.com/xaqee/winnow/blob/main/LICENSE`)

### 4.11 Requirements

| | |
| --- | --- |
| macOS | 26 or later |
| Mac | Apple silicon (M-series). Intel Macs are not supported. |
| Language | English |
| Internet | Not needed. Winnow works fully offline. |
| Permissions | macOS asks before Winnow reads Desktop, Documents, Downloads or removable drives. No Full Disk Access. |
| Optional | Apple Intelligence, for natural-language search and label explanations |
| Download size | **[TBD: from the release build]** |

### 4.12 Support (`#support`)

The app's **Help › Contact Support** opens `xaqee.com/winnow`, so this section must be easy to find. Put Support in
the sticky navigation so visitors arriving from the app find it at once. The app opens the plain page URL; a future
app version could link straight to `#support`.

- **Heading:** Support
- **Contact:** **[TBD: support email, for example support@xaqee.com]**
- **Report a problem:** GitHub Issues → `https://github.com/xaqee/winnow/issues`
- **What to include:** your macOS version, the Winnow version (Winnow › About Winnow), what you did, and what
  happened. If a file list helps, use File › Export: full paths are left out unless you include them.
- **Undo help:** "Moved something by mistake? Open History in Winnow and choose Restore. Anything still in Trash comes
  back to where it was."

### 4.13 FAQ (`#faq`)

Use an accordion with `<details>` elements, plus `FAQPage` structured data (section 8.3).

**Does Winnow delete my files?**
No. Anything you approve moves to Trash, and Winnow never empties Trash. Until you empty it yourself, you can restore
anything from History.

**Does it need Full Disk Access?**
No. macOS asks for access to Desktop, Documents, Downloads or a drive the first time Winnow reads them, like any app.

**Does Winnow upload my files or scan results?**
No. Winnow sends nothing over the internet. Scans, AI and history all stay on your Mac.

**How does it know two files are identical?**
It compares their full contents byte for byte, not just names or sizes. You choose which copy stays, and one always
does.

**What about photos that only look alike?**
Similar files are never selected for you. Winnow shows them side by side with what was compared, so you decide.

**Does it use AI?**
Yes, on your Mac only: Apple's built-in frameworks read text in documents and pictures and compare images. Apple
Intelligence is optional and only helps with search and label explanations. AI never decides what can be removed.

**Will Winnow make my Mac faster?**
Winnow frees storage space. It doesn't tune performance, and it won't claim to.

**Can it remove apps?**
Yes, third-party apps, together with the caches, logs and settings they keep in the standard places. The app must be
closed first. Apple apps, and apps that install system extensions or privileged helpers, are never removed; use the
developer's uninstaller for those.

**Is it safe for my code projects?**
Build folders are matched by reviewed rules (for example, node_modules only next to a package.json) and checked
again right before they move. They go to Trash, so you can restore them.

**Why are some folders skipped?**
Some places hold private or app-managed data: Mail, Messages, Safari, app containers, and Photos and Music libraries.
Winnow never opens them. You can also exclude any folder in Settings.

**Does it work on Intel Macs?**
No. Winnow needs a Mac with Apple silicon and macOS 26 or later.

**Is Winnow free?**
**[TBD: answer once pricing is decided.]** The source code is free under the Apache License 2.0.

### 4.14 Footer

```
Winnow is an open-source project by Xaqee.
Copyright © {current year} Xaqee Private Limited. Winnow is licensed under the Apache License 2.0.
Privacy Policy · Support · Source Code

Apple, Mac, macOS, Finder and Mac App Store are trademarks of Apple Inc., registered in the U.S. and other
countries and regions.
```

Check the trademark line against Apple's current list
(https://www.apple.com/legal/intellectual-property/trademark/appletmlist.html) before launch.

Generate `{current year}` at build or render time, never by hand. The app does the same in its About window.

## 5. Visual design

### 5.1 Colors

These match the app, which uses the brand palette. Define them as CSS custom properties with a dark-mode set.

| Token | Light | Dark | Use |
| --- | --- | --- | --- |
| `--accent` | `#401738` (plum) | `#F0A03F` (orange) | Primary button, controls |
| `--on-accent` | `#FBF1EA` (cream) | `#2B0F26` (deep plum) | Text on the primary button |
| `--link` | `#A63D70` (magenta) | `#F0A03F` (orange) | Links and labels |
| `--accent-soft` | `#A63D70` at 10% | `#C2447F` at 22% | Selected states |
| `--text` | `#2A1526` (ink) | `#FBF1EA` (cream) | Body text |
| `--muted` | `#5E4A58` | `#BBA6B3` | Secondary text |
| `--background` | `#FFFFFF` | `#2B0F26` (deep plum) | Page background |

**Sweep gradient** (bars, rings, dividers; never a wash behind text): `#A63D70` at 0%, `#DD6A4C` at 55%, `#F0A03F`
at 100%. On dark: `#C2447F`, `#F0825A`, `#FFC861`.

Chart colors (only if you draw charts): `#2563C9`, `#A16207`, `#BE3A6E`, `#007E9E`, `#C2410C`, `#8B5CC7`, `#4B7A32`.

**Backdrop:** the app's windows sit on a faint wash over white: magenta at the top left, orange at the top right,
coral at the bottom left and plum at the bottom right (see `00-about-overview.png`). In dark mode it is deep plum
with magenta and plum fields. A subtle version of it behind the hero ties the site to the app.

**The app icon:** the icon in the app is still the earlier deep-blue artwork, not yet redrawn in plum. Use the icon
as an image only.

### 5.2 Typography

Use the system font stack so Apple devices render San Francisco and other devices use their own system font:

```css
font-family: -apple-system, BlinkMacSystemFont, "Segoe UI", Roboto, "Helvetica Neue", Arial, sans-serif;
```

Don't self-host SF Pro: Apple's font license doesn't allow it on websites. The wordmark is simply "Winnow" set bold
with slightly tight tracking (−0.5 px at 28 px), the same as in the app.

### 5.3 Layout and behavior

- Responsive from 320 px wide, with no horizontal scrolling. The feature grid collapses to one column under about
  720 px.
- Dark mode follows `prefers-color-scheme`; provide light and dark screenshots (section 7.2).
- Respect `prefers-reduced-motion`: no parallax or auto-playing animation when it is set.
- Accessibility: WCAG 2.2 AA contrast, descriptive alt text for every screenshot (suggested text below), visible
  focus states, and a skip-to-content link.
- Performance: AVIF or WebP screenshots with PNG fallback, lazy-load everything below the hero, and keep the hero
  image under about 250 KB.

## 6. Privacy policy page: `xaqee.com/winnow/privacy`

App Store Connect requires a privacy policy URL. This page **must match the in-app policy word for word**. The
source of truth is `App/Features/About/PrivacyPolicyView.swift`, and the in-app effective date is `AppInfo.privacyPolicyDate`
in `App/Features/About/AboutView.swift`. Whenever the app's policy changes, update this page in the same release.

---

**Winnow Privacy Policy**

Effective 11 December 2026

Winnow does not collect, share or sell any information about you. It has no accounts, analytics or advertising, and
it sends nothing over the internet. Everything it reads and keeps stays on this Mac.

**What Winnow reads**

- Only the folders and drives you choose to scan. At first these are Desktop, Documents, Downloads, Pictures, Movies
  and Music in your home folder; you can turn any of them off or add others.
- With app caches on, it also measures known cache and developer folders in your Library folder. The Applications
  screen lists your apps and the files they keep.
- A scan reads names, sizes, dates and file fingerprints. With “Understand what is inside files” on, it also reads the
  text in documents, recognizes text in screenshots and scanned pages, and compares pictures and videos, all on this
  Mac.
- It never opens Mail, Messages or Safari data, app containers, the iCloud Drive and cloud storage folders in your
  Library, or Photos and Music libraries.

**What Winnow keeps on this Mac**

- The results of your last scan (names, sizes and fingerprints, never file contents), so it can reopen them.
- A history of each cleanup, so you can restore files that are still in Trash. It is kept for 90 days unless you
  choose otherwise.
- Your category corrections, free-space readings for the storage trend, and your settings.
- You can clear history, corrections, saved results and free-space readings in Settings › Data.

**Apple Intelligence (optional)**

- Off unless you turn on “Use Apple Intelligence on this Mac”. Then the search phrases you type, the names of the
  scanned locations, and a file’s name and label evidence when you ask about a label are handled by Apple’s on-device
  model.
- They are not sent to Apple or anyone else, and the model cannot open or change files.

**Permissions and notifications**

- macOS asks before Winnow can read your Desktop, Documents, Downloads or removable drives. You can change this in
  System Settings › Privacy & Security › Files and Folders. Full Disk Access is not needed.
- Notifications are optional. They come from this Mac only and open Winnow when clicked.

**Exports**

- Exports of findings or history are saved only where you choose. Full paths are left out unless you include them.

**Changes to this policy**

- If this policy changes, the new version comes with an app update and shows a new effective date.

**Contact**

- Questions about privacy or Winnow? Contact Xaqee Private Limited at **[TBD: email]**, **[TBD: postal address]**.

---

**Web-only notes for this page:**

- Only the Contact section differs from the app (the app links here instead of listing contact details). Adding the
  publisher's name and address is recommended for a policy hosted on the web.
- This policy covers the **app**. The **website** needs its own privacy policy (Xaqee's site-wide one) if the site
  uses analytics, cookies or forms. The in-app policy already tells people that "that site's own privacy policy
  applies" when they open the support page. For consistency with the product, consider cookie-free analytics, or
  none, on the Winnow pages.

## 7. Assets

### 7.1 Logo and icon

| Asset | Where in the repository | Size | Use |
| --- | --- | --- | --- |
| Logo artwork (square, no text) | `docs/logo.png` | 1254 × 1254 | Source for site graphics and the social image |
| App icon (macOS tile) | `App/Resources/Assets.xcassets/AppIcon.appiconset/icon_512x512@2x.png` | 1024 × 1024 | Hero, favicon source, App Store badge area |

- **Favicon:** generate 32 px, 180 px (apple-touch-icon) and 512 px versions from the app icon, using the smaller
  crop that `Scripts/make-icon.swift` uses at small sizes so the brush stays legible.
- **Wordmark:** there is no wordmark image. Set "Winnow" as live text (section 5.2).
- **Don't** add text or other elements to the icon, recolor it, or put it on a busy background.

### 7.2 Screenshots

`Scripts/demo.sh snapshots` captures every screen against a generated demo folder, so no personal files appear.
**Never publish screenshots of a real home folder.**

> **Before capturing:** the sandboxed Debug build can't read the demo folder (it lives in the system temp folder),
> so the current snapshots show empty results. Until that's fixed, capture with a non-sandboxed Debug build, or fix
> the demo first. Capture at **2× (at least 2360 px wide for the main window)**; the current files are 1× (1180 × 780),
> which looks soft on Retina screens.

| File (in `build/snapshots/`) | Section | Suggested alt text |
| --- | --- | --- |
| `05-overview.png` | Hero, Overview card | Winnow's Overview showing free space, the cleanup plan, and what the scan found |
| `21-overview-dark.png` | Hero (dark mode) | Winnow's Overview in dark appearance |
| `06-explorer.png` | Disk Explorer | A treemap of folders sized by the space they use |
| `08-duplicates.png` | Identical Copies | Groups of identical files with the copy to keep marked |
| `09-similar.png` | Similar Files | Two similar pictures compared side by side |
| `11-categories.png` | Smart Categories | Files sorted into categories such as screenshots and receipts |
| `12a-categories-phrase.png` | Smart Categories | Searching categories with the phrase "receipts from 2024" |
| `13-caches.png` | Caches | App caches with explanations of what rebuilding costs |
| `15-large.png` | Large Files | A sortable list of large and old files |
| `15c-apps.png` | Applications | Installed apps with the caches and settings they keep |
| `15a-developer.png` | Developer | Project build folders found next to their projects |
| `17-plan-sheet.png` | How it works, step 4 | The confirmation sheet listing items to move to Trash |
| `19-history.png` | History | A list of past cleanups with restore buttons |
| `00-about-safety.png` | "What Winnow never does" | Winnow's safety principles |
| `01-welcome.png` | How it works, step 1 | The welcome screen with Winnow's three promises |

### 7.3 Social sharing image

1200 × 630 px: the app icon on the left; "Winnow" and "Free up space. Keep what matters." on the right, over the
soft gradient backdrop. Keep important content inside the central 1100 × 560 area.

### 7.4 Mac App Store badge

Use only Apple's official "Download on the Mac App Store" badge artwork, unmodified, at Apple's minimum size, and
only once the listing is live. Follow the App Store Marketing Guidelines
(https://developer.apple.com/app-store/marketing/guidelines/). Link it to the listing URL **[TBD]**.

## 8. SEO and metadata

### 8.1 Product page

```html
<title>Winnow: Disk Space Cleanup for Mac | Xaqee</title>
<meta name="description" content="See what fills your Mac, understand it in plain language, and choose what goes. Winnow scans on your Mac, moves only what you approve to Trash, and is open source.">
<link rel="canonical" href="https://xaqee.com/winnow">

<meta property="og:type" content="website">
<meta property="og:title" content="Winnow: Free up space. Keep what matters.">
<meta property="og:description" content="A private, open-source storage cleanup app for Mac. Scanning only reads; files go to Trash so you can put them back.">
<meta property="og:url" content="https://xaqee.com/winnow">
<meta property="og:image" content="https://xaqee.com/winnow/og.png">
<meta name="twitter:card" content="summary_large_image">
```

### 8.2 Privacy page

```html
<title>Privacy Policy – Winnow | Xaqee</title>
<meta name="description" content="Winnow collects nothing. Scans, AI and history stay on your Mac, and the app sends nothing over the internet.">
<link rel="canonical" href="https://xaqee.com/winnow/privacy">
```

### 8.3 Structured data (JSON-LD)

On the product page:

```json
{
  "@context": "https://schema.org",
  "@type": "SoftwareApplication",
  "name": "Winnow",
  "alternateName": "Winnow: Disk Space Cleanup",
  "description": "See what fills your Mac, understand it in plain language, and choose what goes.",
  "applicationCategory": "UtilitiesApplication",
  "operatingSystem": "macOS 26 or later",
  "processorRequirements": "Apple silicon",
  "softwareVersion": "1.0.0",
  "url": "https://xaqee.com/winnow",
  "image": "https://xaqee.com/winnow/og.png",
  "license": "https://www.apache.org/licenses/LICENSE-2.0",
  "publisher": {
    "@type": "Organization",
    "name": "Xaqee Private Limited",
    "url": "https://xaqee.com"
  },
  "offers": {
    "@type": "Offer",
    "price": "[TBD]",
    "priceCurrency": "[TBD]"
  }
}
```

Add a `FAQPage` block containing the questions and answers from section 4.13. Update `softwareVersion` with each
release.

### 8.4 Keywords to cover naturally

Mac storage cleanup, free up disk space on Mac, find duplicate files on Mac, large files Mac, clear app caches Mac,
remove node_modules, Xcode DerivedData cleanup, private storage analyzer, open-source Mac cleaner app.
Avoid "Mac Cleaner" as a heading or name; using "Mac cleaner app" inside a sentence is fine.

## 9. App Store Connect values that come from this site

| Field | Value |
| --- | --- |
| Name | Winnow: Disk Space Cleanup |
| Subtitle (30 characters max) | **[TBD]**, for example "Free up space. Keep what matters." (33 characters, too long) or "See what fills your Mac" (23) |
| Support URL | https://xaqee.com/winnow |
| Marketing URL | https://xaqee.com/winnow |
| Privacy Policy URL | https://xaqee.com/winnow/privacy |
| Copyright | {release year} Xaqee Private Limited |
| App Privacy | **Data Not Collected**. This matches the app's privacy manifest (`App/Resources/PrivacyInfo.xcprivacy`: no tracking, no collected data). |
| Category | Utilities (matches `LSApplicationCategoryType`) |

## 10. Direct download (if offered)

For each version tag, the Release workflow (`.github/workflows/release.yml`) attaches `Winnow-<version>.dmg` and
its SHA-256 checksum to the GitHub release. Once the Developer ID secrets are set, the disk image is signed,
notarized and stapled; until then releases are test pre-releases that macOS warns about, so don't link to them
from the website ([Documentation/Releasing.md](../Documentation/Releasing.md)).

- Link the download button to the release page, `https://github.com/xaqee/winnow/releases/latest`, or host a copy
  of the disk image at a stable, versioned URL such as `https://xaqee.com/winnow/download/Winnow-1.0.0.dmg`.
- Show the version, release date, size and SHA-256 next to the download button.
- Add short install steps: "Open the disk image, drag Winnow to Applications, then open it from Applications."
- Winnow has no built-in updater yet, so the page is where people find new versions. Keep a short "What's new"
  list or a link to GitHub Releases.

## 11. Launch checklist

**Content**
- [ ] All **[TBD]** items in this brief are filled in: price, distribution, release date, contact email, postal
      address, App Store ID and link, download size.
- [ ] The FAQ "Is Winnow free?" answer is written.
- [ ] The privacy page matches the in-app policy word for word, including the effective date.

**Product and legal**
- [ ] The GitHub repository `xaqee/winnow` is public, and its README links back to `xaqee.com/winnow`.
- [ ] Trademark clearance for "Winnow" in software (Nice class 9) is confirmed for the markets you sell in.
- [ ] macOS 26 behavior is verified on real hardware before the site says "macOS 26 or later". So far the app is
      tested on macOS 27 only; if 26 isn't verified by launch, state the tested version instead.
- [ ] App Store Connect URLs (section 9) are live and return HTTP 200 over HTTPS.

**Assets**
- [ ] Screenshots are recaptured from the demo at 2×, in light and dark, with real-looking results (section 7.2).
- [ ] The social image (`og.png`, 1200 × 630) and favicons are generated from the app icon.
- [ ] Every image has alt text.

**Technical**
- [ ] `https://xaqee.com/winnow` and `/winnow/privacy` work with and without a trailing slash (redirect one form to
      the other with a 301).
- [ ] The `#support`, `#privacy`, `#faq` and `#features` anchors exist.
- [ ] The footer copyright year is generated automatically.
- [ ] Lighthouse scores: accessibility 100, performance 90 or higher, on mobile.
- [ ] Structured data passes Google's Rich Results Test.

## 12. Keeping the site in sync with the app

Update the website whenever one of these changes in the app:

| Change in the app | Update on the site |
| --- | --- |
| Privacy policy text or `AppInfo.privacyPolicyDate` | The privacy page (section 6) |
| A feature is added or removed | Features (4.5), FAQ (4.13), structured data |
| Supported macOS or hardware | Requirements (4.11), hero small print, structured data |
| New release | Version and download details (section 10), `softwareVersion` |
| Support or source URL in `AboutView.swift` | Must keep pointing here. Never retire the old URLs (section 2). |
