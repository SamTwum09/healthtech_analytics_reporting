# Storage memo: should any of this move to a document or key-value database?

- **Date:** 2 December 2026
- **Author:** Samuel Twum
- **Question from:** Dr Efua Mensah. Half the team wants indexes on the clinical database; half wants to move everything to MongoDB.

## Recommendation

**Keep everything on PostgreSQL. Do not add indexes to the clinical database, and do not move to MongoDB.** Neither proposal fixes the problem. The reporting layer already does: all four questions answer in 1–5 milliseconds at today's size and at three times it, against 1–15 seconds before (`docs/measurement_report.md`). A document or key-value store would earn its place only for a few specific future workloads, named below, and none of them exists today.

## What the data and the questions are like

The records are tightly connected: a visit belongs to a patient, a doctor, a specialty and a department, and carries diagnoses, procedures and bills. Every leadership question cuts across all of them, adding up two years of visits by specialty and month, matching each stay to the same patient's next one, and pairing diagnoses with procedures. Leadership will also ask new questions nobody has written yet.

## Why that points to staying relational

- **The questions are about many records at once, not one record at a time.** That is what a relational database does well, and the weak spot of a document store, which is fast at fetching one whole record and awkward at questions its designer did not plan for.
- **Most of what was wrong came from rules nobody enforced.** No links between tables, free-text codes, nothing to stop a bill being entered twice: most of the thirteen findings. A document store enforces fewer rules, so it would make this worse. The reporting layer enforces more: links between all its tables, history that cannot overlap, and seven checks before any figure is published.
- **Copying details into each record would bring back the history problem.** If each visit carried its doctor's department inside it, a move would mean either rewriting every past visit (so the past shows today's department, the exact thing compliance flagged) or keeping stale copies with no way to tell which is right.
- **The reporting layer already uses the idea people like about NoSQL.** It is shaped around the questions to be answered (four small summary tables), but keeps the ability to answer new questions.
- **Indexes on the clinical database are forbidden, and would not help: measured, not assumed.** The brief rules them out, so I tested them on a throwaway copy with the same data. With the best indexes I could design, the four questions still took 3.4 to 17.5 seconds each at next year's size; the database used the indexes for at most one of the four, and at that size not reliably even for that one, because the questions read every row, and an index helps find a few rows, not add up all of them (`docs/measurement_report.md`, "The simpler alternative, measured"). Each index would also add work to every bedside entry, and none would fix a single wrong number (the readmission rate would still read 25 % instead of 6 %).

**What would have to be true for MongoDB to be the right answer:**
- the main job would be fetching or saving one patient's whole record at a time, not reporting across patients;
- the records would have no fixed shape;
- the volume would be more than one server can hold.

None of these describes HealthTech's reporting, and the brief rules out new products this year anyway.

**On "one database can be consistent or always available, but not both".** That trade-off only applies when data is spread over several machines that can lose contact. The reporting layer is one server, so it does not arise. It does arise for the proposal to move the *clinical* system to a spread-out document store: two copies of a medication record briefly disagreeing is a patient-safety and compliance question, not a reporting one.

## Where the other answer does fit

| Workload (none needed today) | Kind of store that fits | What would justify it | What to try first |
|---|---|---|---|
| A clinician screen showing one patient's whole history at once | Document | Many such screens per second, with PostgreSQL measured too slow | Return the history as one JSON document from PostgreSQL |
| Ready-made dashboard answers for many viewers at once | Key-value cache | Hundreds of simultaneous viewers, with the summaries measured as the bottleneck | Load-test the current summaries |
| Incoming messages with no fixed shape (lab feeds, devices) | Document | A new feed whose shape varies by sender | Store them in a JSON column in PostgreSQL |

## What my recommendation costs

- **More tables to own.** The reporting layer adds 16 reporting tables (plus working copies and run logs) and a nightly rebuild: up to 1 min 24 s at today's size and 4 min 24 s at three times it with the final code (6 min 34 s seen with an earlier version). It also uses disk space for its indexes and working copies (`evidence/index_sizes.txt`).
- **Somebody has to own it.** One named person (or two) must read the morning trust check, act on a failed night, and keep the readmission and revenue definitions agreed with leadership. Everything is documented and re-runnable, so it does not depend on one person, but it does need an owner.
- **Figures are as of last night**, not live.

## What I could not verify

- **No document or key-value store was tested.** The brief rules out new products, so this rests on how the work is shaped and on PostgreSQL measurements.
- **Many simultaneous users were not measured.** Every timing was taken with one user.
- **HealthTech's future plans are unknown:** whether a patient-facing app, device feeds or live dashboards are coming, the cases where the other answer might matter.
- **The MongoDB proposal itself was not seen in detail.** I responded to "move everything to MongoDB" as stated.
