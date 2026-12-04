# Implementation Plan - Server-Side Search for Transactions

To ensure search accuracy and handle pagination / large transaction sets correctly across the History screen, we will migrate from client-side filtering to **server-side search** on FastAPI (`finaserver`) and update the Flutter mobile client (`projectfina`).

## User Review Required

> [!IMPORTANT]
> This plan implements server-side search by adding a `q` parameter to `GET /transactions` on the FastAPI backend and passing the search query from the History screen.

## Proposed Changes

### finaserver

#### [MODIFY] [transaction.py](file:///home/trung/DataLinux/sandbox/FinA/finaserver/app/routers/transaction.py)
- Update `get_transactions` endpoint to accept `q: Optional[str] = Query(default=None)`.
- Add SQL `WHERE` conditions for searching across `t.content`, `t.amount`, `t.notes`, and `t.tags` using `LIKE '%q%'`.

### projectfina

#### [MODIFY] [transaction_service.dart](file:///home/trung/DataLinux/sandbox/FinA/projectfina/lib/services/transaction_service.dart)
- Update `getTransactions` function to accept `String? query` and append `q` query parameter if provided.

#### [MODIFY] [history_screen.dart](file:///home/trung/DataLinux/sandbox/FinA/projectfina/lib/screens/history_screen.dart)
- Pass `query: _searchQuery` into `getTransactions` inside `_load()`.
- Trigger `_load()` (or debounced reload) when search query changes.
- Remove client-side `_filteredTxns` and render `_txns` directly.

## Verification Plan

### Automated Tests
- Test FastAPI `/transactions?q=...` endpoint using Python test script or curl.
- Run `analyze_file` on modified Dart files.

### Manual Verification
- Test searching by content, amount, notes, and tags on the History screen.
