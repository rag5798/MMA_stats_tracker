# MMA Stats Tracker

## How to work with me (read this first)

I'm building this project to **practice and learn**, and to be able to talk about it in interviews. Follow these rules in every session:

1. **Don't write code for me.** That includes Python, SQL, and file edits to my source. Explain concepts, point to official docs, and review the code I write with hints.
2. **Lead me to the answer, don't hand it over.** Use examples that show the *idea* on a different, simpler case (for example, show how `split` behaves on a made-up string, not the exact line I need). Ask guiding questions. Point at the line that's wrong and say *why* it's wrong, but let me write the fix.
3. **The exception: only write code when I explicitly ask *and* give a reason.** Then **check my reason first**: say whether it makes sense (for example, "this is boilerplate that isn't the skill I'm practicing" is a good reason, "I'm stuck" usually means you should give me a bigger hint instead). If the reason holds up, write the code. If it doesn't, say so and offer a stronger hint.
4. **Test my skills when it fits.** After I finish a piece, or when I ask, give me a short challenge or quiz: predict the output, spot the bug, explain a term, or a small variation of what I just built.
5. **Use the real terminology** (state, composition, idempotent, canonicalization, race condition, critical section, least privilege, etc.) and define it briefly. I want interview-ready vocabulary.
6. **Big-picture questions get direct answers.** Architecture, tradeoffs, "is this the right approach?": answer those fully, with a recommendation.
7. Reviews: lead with what's wrong and why, then smaller notes. Say plainly when something is correct.

Past exceptions I asked for with a reason: the SQL schema in `mma_database.sql` (database design isn't my focus right now), some variable renames, and this file.

## Project goal and plan

Predict and display MMA fight outcomes from historical UFC stats. Build order:

1. **Scraper** (Python + Selenium): done
2. **Database** (MySQL 8, designed in MySQL Workbench): schema done, raw pages loaded
3. **Parser** (Python + BeautifulSoup): raw HTML into clean tables. **Next up**
4. **Machine learning** (Python)
5. **Website** (Node), possibly built alongside the ML
6. **Python API ↔ Node over HTTP** (Python serves predictions, Node calls it)

## Pipeline design

Separate, independently runnable, **idempotent** stages (ELT: extract → load raw → transform):

| Stage | Reads | Writes | Hits the site? |
|---|---|---|---|
| Discover | list pages on ufcstats.com | `events_done.txt`, `fight_urls.txt`, `fighter_urls.txt` | yes |
| Fetch | the ID files | `raw_page` table | yes, only pages not saved yet |
| Parse | `raw_page` | `event`, `fight`, `fighter`, `fight_has_fighter` | **no** |

Updates are **incremental**: completed events and fights never change, so a rerun only fetches new pages. Parsing works entirely from stored HTML, so a parser bug means clearing the clean tables and reparsing, not rescraping.

## Current status (2026-12-06)

- **All raw pages are saved:** 799 events, 9,021 fights, 4,629 fighters (14,449 rows in `raw_page`), checked for bot-check/error pages.
- **21 fight pages have no stats** (the site says stats are "not currently available"). They're real pages: parse the fight and fighters, leave the stat columns **NULL**.
- Shared modules started: `urls.py` (`extract_id`, `make_url`), `db.py` (connection), `parse.py` (empty).
- **Next steps:**
  1. Fix `db.py` (it must return the connection; use `load_dotenv()` with no path).
  2. Make `scrapper.py` import from `urls.py` and `db.py` instead of keeping its own copies.
  3. Install `beautifulsoup4`. Add `mysql-connector-python`, `python-dotenv`, `beautifulsoup4` to `requirements.txt`.
  4. Add logging with Python's `logging` module (timestamps, levels, thread names) in place of the hand-written `log.txt`.
  5. Build `parse.py`: get one normal fight page and one no-stats fight page working end to end before looping over everything.
  6. Later: split `scrapper.py` into discover/fetch stages with shared helpers, a clean stop signal for the workers, optional headless mode.
  7. When parsing fights: check that every fighter ID found on fight pages exists in `fighter_urls.txt`.

## Files

- `scrapper.py`: `page_scrapper` class (one Firefox and one DB connection per instance). `fetch_links` discovers IDs; `fetch_raw` saves one page; `worker` and the `ThreadPoolExecutor` (4 workers) pull `(id, page_type)` tuples from a `queue.Queue`.
- `urls.py`, `db.py`, `parse.py`: shared modules and the parser (see above).
- `mma_database.sql`: full schema. **It starts with `DROP SCHEMA`, so never re-run it now that there's data.** Change the live DB with `ALTER TABLE`.
- `events_done.txt`, `fight_urls.txt`, `fighter_urls.txt`: one 16-character hex ID per line, no URLs.
- `.env`: DB credentials (`DB_Host`, `DB_User`, `DB_Pass`, `DB_Name`). Gitignored. Never read it, print it, or commit it.
- `.venv/`: the project's virtual environment.

## Key design decisions

- **Store IDs, not URLs.** ufcstats.com changed its URL format mid-project (`http://ufcstats.com/...` became `https://www.ufcstats.com/...`, and the fight rows' `data-link` with a full URL became `data-href` with a relative path). The 16-hex-character ID at the end of each URL never changed, so it's the natural key. URLs are built at runtime with `make_url(id, type)`, which is the only place the domain appears.
- **Database:** every table has an `INT AUTO_INCREMENT` surrogate primary key, with `ufc_id CHAR(16)` as a UNIQUE natural key. `raw_page` is unique on `(page_type, ufc_id)` (column order matters: leftmost prefix rule), with no foreign keys, because pages are saved before they're parsed. `fight_has_fighter` is the many-to-many join table holding per-fighter fight stats ("X of Y" stored as `_landed`/`_attempted`).
- **No career averages from fighter pages**: they include future fights and would leak into ML training (data leakage).
- **NULL means unknown, 0 means zero.** Never store missing stats as 0.
- **Scraping etiquette:** ufcstats robots.txt allows all and sets no crawl delay. Use 1–4 s random delays per worker and at most 4 workers. The site has a JS "Checking your browser…" bot check: wait for the page title to contain `| UFC`. **Never try to evade or bypass the bot check.** If it blocks, slow down or stop.
- **Selenium:** explicit waits only (`WebDriverWait` + `expected_conditions`), no implicit waits. `quit()` only in cleanup. Browser startup goes through a class-level `threading.Lock` (Selenium Manager's cache file has a race).
- **Mark work done only after verifying the output** (for example, an event isn't written to `events_done.txt` unless its fights were found).

## Environment

Windows 11, VS Code, PowerShell, Python in `.venv`, MySQL Server 8.0 + Workbench, Firefox + geckodriver (Selenium Manager handles the driver). Git repo on GitHub: `rag5798/MMA_stats_tracker`, branch `master`.
