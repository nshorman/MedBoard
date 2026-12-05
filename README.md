# Internal Medicine P2 — Native Flutter App (Phase 1)

Native Android (and iOS-ready) Flutter application powered by an indexed **SQLite FTS5** database (**15,227 questions across 10 Q-banks, 18 chapters, and 1,734 clinical images**).

## Phase 1 Features
- Instant **SQLite FTS5** full-text search (< 1 ms across 15,227 questions).
- All 10 Q-banks & 18 standardized chapters + clinical images loaded natively from SQLite BLOBs.
- **Concise / Full** Clinical Breakdown, Progressive Smart Hints, Clinical Clues, and 4 Themes (`Light / Dark / Sepia / Night`).
- Unified **Difficulty (1–5★)**, Pearl Quick-Tags, Personal Clinical Notes, and **`🚩 Report`** to Admin.
- **Firebase Auth (`Username + Password`)**, **Firestore Cloud Sync (`imp2-5bd05`)**, **20-Question Free Trial Gate**, and **Multi-Device Limit** compatibility with the Web/Admin panel.
- Screenshots **allowed** (no `FLAG_SECURE`).

## How to Build APK on GitHub Actions
1. Create a new **Private** repository on GitHub (e.g. `IMP2-Flutter-Native`).
2. Push all files from this ZIP using **Gitling** or `git push`.
3. Open the **Actions** tab → download **`InternalMedicineP2-Native-Phase1-APK`** once the build finishes.
