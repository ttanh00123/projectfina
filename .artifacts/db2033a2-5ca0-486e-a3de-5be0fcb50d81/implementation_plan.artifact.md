# Implementation Plan - Add Search Functionality to History Screen

This plan details adding a search bar to the History screen (`HistoryScreen`), allowing users to filter transactions in real-time by **content**, **amount**, **note**, and **tags**.

## Proposed Changes

### projectfina

#### [MODIFY] [history_screen.dart](file:///home/trung/DataLinux/sandbox/FinA/projectfina/lib/screens/history_screen.dart)
- Add search controller and search query state (`_searchCtrl`, `_searchQuery`).
- Update `_FilterBar` to include a search `TextField` with search icon and clear button.
- Implement client-side matching helper `_matchesSearch(txn, query)` checking:
  - `content`
  - `amount` (raw string, rounded integer, and formatted currency string)
  - `note` / `notes`
  - `tags` / `tag`
- Update list rendering to use filtered transactions list (`_filteredTxns`).
- Update empty state view when search yields no results.

## Verification Plan

### Automated Tests
- Run `analyze_file` on `history_screen.dart`.

### Manual Verification
- Test entering keywords matching content, amount, notes, and tags on the History screen.
