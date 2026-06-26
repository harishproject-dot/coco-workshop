# PRD-Driven Update: Artifact Index

This document lists all artifacts produced during the SILVER_AP_INVOICES PRD-driven update. Use it to review the change, rerun validation, or invoke the PRD Evaluator skill on future PRDs.

---

## PRD Input Files

| File | Purpose |
|------|---------|
| `sample_business_requirements_source_onboarding.csv` | Defines new source systems (Baan IV, Workday), platforms, regions, ingestion patterns |
| `sample_business_requirements_column_mapping.csv` | Column-level mapping from each source to the Silver target schema |
| `sample_business_requirements_business_rules.csv` | Business rules (BR-001 through BR-010): status normalization, dedup, currency handling, etc. |

---

## Analysis & Planning

| File | Purpose |
|------|---------|
| `notes/02_prd_change_plan.md` | Gap analysis between PRD and the pre-existing DT — documents all conflicts, open questions, and the proposed DDL delta |
| `notes/03_silver_ap_invoices_implementation.md` | Final implementation record: full DDL, source mapping explanation, 6 assumptions for engineering review, and all validation results |

---

## Executable SQL

| File | Purpose |
|------|---------|
| `sql/03_silver_ap_invoices_prd_update.sql` | The `CREATE OR REPLACE DYNAMIC TABLE` DDL + 6 validation queries. Runnable end-to-end to recreate and verify the DT. |
| `sql/02_silver_ap_invoices_proof.sql` | Prior version proof-of-concept (pre-PRD). Retained for comparison. |

---

## PRD Evaluator Skill (Reusable)

| File | Purpose |
|------|---------|
| `.cortex/skills/prd-to-dt-plan/SKILL.md` | Project skill definition — invoke with `/prd-to-dt-plan` to analyze any XLSX PRD against a target Dynamic Table |
| `.cortex/skills/prd-to-dt-plan/scripts/parse_prd.py` | XLSX parser (emits JSON). Run via `pip install -q openpyxl && python3 .cortex/skills/prd-to-dt-plan/scripts/parse_prd.py --file <path>` |

### How to use the skill

```
/prd-to-dt-plan
```

Provide:
- `prd_path` — path to an XLSX business requirements file
- `target_dynamic_table` — fully qualified DT name (e.g., `COCO_WORKSHOP.PIPELINE_LAB.SILVER_AP_INVOICES`)

The skill parses the PRD, extracts sources/fields/rules, compares against the live DT schema, surfaces open questions, and produces a structured implementation plan.

---

## How to Review This Change

1. Read `notes/02_prd_change_plan.md` for the gap analysis and open questions
2. Read `notes/03_silver_ap_invoices_implementation.md` for the full implementation rationale
3. Run `sql/03_silver_ap_invoices_prd_update.sql` to recreate the DT and execute all validation queries
4. Check the 6 assumptions in section 3 of the implementation notes — these need engineering sign-off

---

## How to Rerun Validation Only

Execute the validation section of `sql/03_silver_ap_invoices_prd_update.sql` (lines after the `VALIDATION QUERIES` header), or run individually:

```sql
-- Status mapping correct?
SELECT SOURCE_SYSTEM, APPROVAL_STATUS, COUNT(*) FROM COCO_WORKSHOP.PIPELINE_LAB.SILVER_AP_INVOICES WHERE SOURCE_SYSTEM IN ('BAAN','WORKDAY') GROUP BY 1,2 ORDER BY 1,2;

-- Baan dedup working?
SELECT INVOICE_NUMBER, COUNT(*) AS cnt FROM COCO_WORKSHOP.PIPELINE_LAB.SILVER_AP_INVOICES WHERE SOURCE_SYSTEM='BAAN' GROUP BY 1 HAVING cnt>1;

-- Payment terms raw?
SELECT SOURCE_SYSTEM, PAYMENT_TERMS, COUNT(*) FROM COCO_WORKSHOP.PIPELINE_LAB.SILVER_AP_INVOICES WHERE SOURCE_SYSTEM IN ('BAAN','WORKDAY') GROUP BY 1,2 ORDER BY 1,2;
```
