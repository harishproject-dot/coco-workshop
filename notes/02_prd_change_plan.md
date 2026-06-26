# PRD-to-Silver Change Plan: SILVER_AP_INVOICES

**PRD Source:** `sample_business_requirements_column_mapping.csv`
**Target:** `COCO_WORKSHOP.PIPELINE_LAB.SILVER_AP_INVOICES`

---

## 1. Summary of Requested Changes

The PRD adds **two new source systems** (Baan IV, Workday) to the existing `SILVER_AP_INVOICES` Dynamic Table, which currently unions SAP and Oracle. The column mapping file defines how 16 Baan source columns and 16 Workday source columns map to the existing 18-column Silver schema.

**Key observations from comparing the PRD against the current DT:**

- The DT **already contains** Baan and Workday UNION ALL branches — these sources were implemented ahead of (or concurrent with) this PRD.
- The PRD specifies columns `BAN_COMPANY` and `WD_TENANT_ID` should be **dropped** at Silver, but the current DT maps them to `ORG_ID` and keeps them.
- The PRD says payment terms should remain **as-is** (no normalization at Silver), but the current DT applies `UPPER(REPLACE(...))` transforms to both Baan and Workday payment terms.
- The PRD says `BAN_STATUS` should use explicit CASE mapping (`POSTED→APPROVED`, `PENDING→PENDING`), but the current DT uses a generic `UPPER(BAN_STATUS)` which would pass through "POSTED" without mapping it to "APPROVED".
- The PRD specifies `LINE_DESCRIPTION` as the target column name, but the current DT uses `DESCRIPTION`.

---

## 2. Source-to-Silver Mapping Summary

### Baan IV → Silver

| Source Column | Silver Column | Transform | Notes |
|---|---|---|---|
| BAN_INVOICE_ID | INVOICE_ID | Direct | PK, format BAN-NNN |
| BAN_INVOICE_REF | INVOICE_NUMBER | Direct | Dedup key (BR-003) |
| BAN_VENDOR_CODE | VENDOR_ID | Direct | Format BV-NNN |
| BAN_VENDOR_DESC | VENDOR_NAME | Direct | UTF-8 special chars |
| BAN_INV_DATE | INVOICE_DATE | Direct | YYYY-MM-DD |
| BAN_PAY_DATE | DUE_DATE | Direct | |
| BAN_AMOUNT | INVOICE_AMOUNT | Direct | Always positive |
| BAN_CURR | CURRENCY_CODE | Direct | EUR, GBP |
| BAN_PAY_TERMS | PAYMENT_TERMS | **Keep as-is** | N30/N60 — normalize at Gold |
| BAN_PO_REF | PO_NUMBER | Direct | ~15% NULL (service invoices) |
| BAN_LINE_DESC | LINE_DESCRIPTION | Direct | May contain Dutch text |
| BAN_GL_CODE | GL_ACCOUNT | Direct | GL-NNN, no cross-map |
| BAN_COST_CTR | COST_CENTER | Direct | BC-XX or BC-XXX (format changed Jan 2025) |
| BAN_STATUS | APPROVAL_STATUS | **CASE map** | POSTED→APPROVED, APPROVED→APPROVED, PENDING→PENDING |
| BAN_CREATED | CREATED_AT | Direct | UTC (converted from CET at extract) |
| BAN_COMPANY | — | **DROP** | Not needed in Silver |

### Workday → Silver

| Source Column | Silver Column | Transform | Notes |
|---|---|---|---|
| WD_INVOICE_ID | INVOICE_ID | Direct | Format WD-NNN |
| WD_INVOICE_NUM | INVOICE_NUMBER | Direct | Format WD-AP-NNNNN |
| WD_SUPPLIER_ID | VENDOR_ID | Direct | Format WS-NNN |
| WD_SUPPLIER_NAME | VENDOR_NAME | Direct | Clean data |
| WD_INVOICE_DATE | INVOICE_DATE | Direct | |
| WD_DUE_DATE | DUE_DATE | Direct | |
| WD_AMOUNT | INVOICE_AMOUNT | Direct | Positive only |
| WD_CURRENCY | CURRENCY_CODE | Direct | USD ~70%, GBP, EUR |
| WD_PAY_TERMS | PAYMENT_TERMS | **Keep as-is** | "Net 30"/"Net 60" — normalize at Gold |
| WD_PO_NUMBER | PO_NUMBER | Direct | ~90% PO coverage |
| WD_MEMO | LINE_DESCRIPTION | Direct | Workday "Memo" = LINE_DESCRIPTION |
| WD_LEDGER_ACCOUNT | GL_ACCOUNT | Direct | Format LA-NNNN |
| WD_COST_CENTER | COST_CENTER | Direct | Format WCC-XXXX |
| WD_APPROVAL_STATUS | APPROVAL_STATUS | **CASE map** | Approved→APPROVED, In Review→PENDING |
| WD_CREATED_DATE | CREATED_AT | Direct | UTC natively |
| WD_TENANT_ID | — | **DROP** | Not needed in Silver |

---

## 3. Open Questions and Assumptions

| # | Item | Why It Matters | Current DT Behavior | Suggested Owner |
|---|---|---|---|---|
| 1 | **Payment terms normalization** — PRD says "keep as-is at Silver, normalize at Gold" but the current DT already applies `UPPER(REPLACE(...))` to Baan (`N→NET`) and Workday (strips spaces). Which is correct? | Inconsistency between PRD and deployed code. If we follow the PRD, downstream Gold logic must handle raw values. | Normalizes at Silver | Sarah Chen / David Kim |
| 2 | **BAN_COMPANY / WD_TENANT_ID → ORG_ID** — PRD says DROP these columns, but the current DT maps them to `ORG_ID`. Should `ORG_ID` be NULLed for these sources or retain the current mapping? | Removing them loses org-level filtering at Silver. SAP/Oracle populate ORG_ID with real values. | Maps to ORG_ID | David Kim |
| 3 | **Column naming: DESCRIPTION vs LINE_DESCRIPTION** — PRD target column is `LINE_DESCRIPTION` but the DT uses `DESCRIPTION`. Which is canonical? | Affects downstream consumers that reference by name. | `DESCRIPTION` | Engineering |
| 4 | **Baan status mapping** — PRD says explicit CASE (`POSTED→APPROVED`) but current DT uses `UPPER(BAN_STATUS)` which would yield `'POSTED'` not `'APPROVED'`. This is a bug if the PRD is authoritative. | Incorrect status values break downstream approval workflows and reporting. | `UPPER()` only | Sarah Chen |
| 5 | **Workday status mapping** — Same issue: PRD says `In Review→PENDING` but `UPPER('In Review')` = `'IN REVIEW'`, not `'PENDING'`. | Same downstream impact as #4. | `UPPER()` only | Sarah Chen |
| 6 | **Baan deduplication (BR-003)** — PRD/BR-003 requires `QUALIFY ROW_NUMBER() OVER (PARTITION BY INVOICE_NUMBER ORDER BY CREATED_AT DESC) = 1` on the Baan branch. The current DT has no dedup logic. | Duplicate invoices inflate AP totals. | No dedup | Karen van der Berg / Engineering |
| 7 | **SOURCE_SYSTEM column width** — Current type is `VARCHAR(7)` (fits "WORKDAY" exactly). If any future source has >7 chars, this will truncate. Is this intentional? | Low risk today, but fragile for future sources. | VARCHAR(7) | Engineering |
| 8 | **Cost center format (BC-XX vs BC-XXX)** — PRD notes both formats coexist in Baan historical data. Pass through as-is, or pad the old format? | Inconsistent format may confuse downstream joins/grouping at Gold. | Not addressed | Marcus Reinhardt |

---

## 4. DDL Delta Plan for SILVER_AP_INVOICES

Assuming open questions are resolved as: follow the PRD (items 1-6 all align to PRD intent), here is the required `CREATE OR REPLACE DYNAMIC TABLE` delta:

### Changes to the Baan branch:

```sql
-- CHANGE 1: Replace UPPER(BAN_STATUS) with explicit CASE
CASE BAN_STATUS
    WHEN 'POSTED' THEN 'APPROVED'
    WHEN 'APPROVED' THEN 'APPROVED'
    WHEN 'PENDING' THEN 'PENDING'
    ELSE UPPER(BAN_STATUS)  -- fallback for unexpected values
END AS approval_status,

-- CHANGE 2: Remove payment terms normalization (keep raw)
BAN_PAY_TERMS AS payment_terms,  -- was: UPPER(REPLACE(BAN_PAY_TERMS, 'N', 'NET'))

-- CHANGE 3: Drop BAN_COMPANY from ORG_ID (set NULL)
NULL AS org_id,  -- was: BAN_COMPANY

-- CHANGE 4: Add dedup logic
QUALIFY ROW_NUMBER() OVER (PARTITION BY BAN_INVOICE_REF ORDER BY BAN_CREATED DESC) = 1
```

### Changes to the Workday branch:

```sql
-- CHANGE 5: Replace UPPER(WD_APPROVAL_STATUS) with explicit CASE
CASE WD_APPROVAL_STATUS
    WHEN 'Approved' THEN 'APPROVED'
    WHEN 'In Review' THEN 'PENDING'
    ELSE UPPER(WD_APPROVAL_STATUS)  -- fallback
END AS approval_status,

-- CHANGE 6: Remove payment terms normalization (keep raw)
WD_PAY_TERMS AS payment_terms,  -- was: UPPER(REPLACE(WD_PAY_TERMS, ' ', ''))

-- CHANGE 7: Drop WD_TENANT_ID from ORG_ID (set NULL)
NULL AS org_id,  -- was: WD_TENANT_ID
```

### Optional (if column rename confirmed):

```sql
-- CHANGE 8: Rename DESCRIPTION → LINE_DESCRIPTION across all branches
-- This is a breaking change — requires downstream impact analysis first
```

---

## 5. Validation Queries to Run After Implementation

```sql
-- V1: Confirm status mapping is correct (no raw source values leaking through)
SELECT SOURCE_SYSTEM, APPROVAL_STATUS, COUNT(*)
FROM COCO_WORKSHOP.PIPELINE_LAB.SILVER_AP_INVOICES
WHERE SOURCE_SYSTEM IN ('BAAN', 'WORKDAY')
GROUP BY 1, 2
ORDER BY 1, 2;
-- Expected: Only 'APPROVED' or 'PENDING' values. No 'POSTED', 'In Review', 'IN REVIEW'.

-- V2: Confirm Baan dedup is working (no duplicate INVOICE_NUMBERs)
SELECT INVOICE_NUMBER, COUNT(*) AS cnt
FROM COCO_WORKSHOP.PIPELINE_LAB.SILVER_AP_INVOICES
WHERE SOURCE_SYSTEM = 'BAAN'
GROUP BY INVOICE_NUMBER
HAVING cnt > 1;
-- Expected: 0 rows

-- V3: Confirm payment terms are stored raw (not normalized)
SELECT SOURCE_SYSTEM, PAYMENT_TERMS, COUNT(*)
FROM COCO_WORKSHOP.PIPELINE_LAB.SILVER_AP_INVOICES
WHERE SOURCE_SYSTEM IN ('BAAN', 'WORKDAY')
GROUP BY 1, 2
ORDER BY 1, 2;
-- Expected: Baan shows 'N30','N60'; Workday shows 'Net 30','Net 60'

-- V4: Confirm ORG_ID is NULL for Baan and Workday (per DROP rule)
SELECT SOURCE_SYSTEM, COUNT(*) AS total, COUNT(ORG_ID) AS non_null_org
FROM COCO_WORKSHOP.PIPELINE_LAB.SILVER_AP_INVOICES
GROUP BY 1;
-- Expected: Baan and Workday have non_null_org = 0

-- V5: Row count sanity check by source
SELECT SOURCE_SYSTEM, COUNT(*) AS row_count
FROM COCO_WORKSHOP.PIPELINE_LAB.SILVER_AP_INVOICES
GROUP BY 1
ORDER BY 1;
-- Compare against Bronze counts to detect data loss

-- V6: Confirm no truncation on SOURCE_SYSTEM
SELECT SOURCE_SYSTEM, LEN(SOURCE_SYSTEM) AS len
FROM COCO_WORKSHOP.PIPELINE_LAB.SILVER_AP_INVOICES
GROUP BY 1, 2;
-- Expected: 'WORKDAY' = 7 chars (fits VARCHAR(7) exactly)

-- V7: Confirm required fields are NOT NULL for Baan/Workday
SELECT SOURCE_SYSTEM,
       COUNT_IF(INVOICE_ID IS NULL) AS null_inv_id,
       COUNT_IF(INVOICE_NUMBER IS NULL) AS null_inv_num,
       COUNT_IF(VENDOR_ID IS NULL) AS null_vendor,
       COUNT_IF(INVOICE_DATE IS NULL) AS null_date,
       COUNT_IF(INVOICE_AMOUNT IS NULL) AS null_amt,
       COUNT_IF(CURRENCY_CODE IS NULL) AS null_curr,
       COUNT_IF(GL_ACCOUNT IS NULL) AS null_gl,
       COUNT_IF(APPROVAL_STATUS IS NULL) AS null_status
FROM COCO_WORKSHOP.PIPELINE_LAB.SILVER_AP_INVOICES
WHERE SOURCE_SYSTEM IN ('BAAN', 'WORKDAY')
GROUP BY 1;
-- Expected: All counts = 0 for required fields
```

---

## Summary

The DT already has Baan/Workday branches but they diverge from the PRD in 6 material ways. The most critical fixes are the status CASE mappings (items 4-5 — currently producing wrong values) and the missing Baan dedup (item 6 — currently allowing duplicate invoices). Items 1-3 are design decisions that need stakeholder sign-off before changing deployed behavior.
