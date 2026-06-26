# SILVER_AP_INVOICES — Updated Dynamic Table Implementation

**Date:** 2026-06-25
**PRD Sources:**
- `sample_business_requirements_source_onboarding.csv`
- `sample_business_requirements_column_mapping.csv`
- `sample_business_requirements_business_rules.csv`

**Target:** `COCO_WORKSHOP.PIPELINE_LAB.SILVER_AP_INVOICES`

---

## 1. Updated Dynamic Table SQL

```sql
CREATE OR REPLACE DYNAMIC TABLE COCO_WORKSHOP.PIPELINE_LAB.SILVER_AP_INVOICES
  TARGET_LAG = DOWNSTREAM
  WAREHOUSE = COCO_WORKSHOP_WH
AS
-- SAP
SELECT
    'SAP'                           AS source_system,
    INVOICE_ID                      AS invoice_id,
    INVOICE_NUMBER                  AS invoice_number,
    VENDOR_ID                       AS vendor_id,
    VENDOR_NAME                     AS vendor_name,
    INVOICE_DATE                    AS invoice_date,
    DUE_DATE                        AS due_date,
    INVOICE_AMOUNT                  AS invoice_amount,
    CURRENCY_CODE                   AS currency_code,
    PAYMENT_TERMS                   AS payment_terms,
    PO_NUMBER                       AS po_number,
    LINE_DESCRIPTION                AS description,
    GL_ACCOUNT                      AS gl_account,
    COST_CENTER                     AS cost_center,
    CASE APPROVAL_STATUS
        WHEN 'APPROVED' THEN 'APPROVED'
        WHEN 'PENDING'  THEN 'PENDING'
        ELSE UPPER(APPROVAL_STATUS)
    END                             AS approval_status,
    CREATED_AT                      AS created_at,
    SAP_COMPANY_CODE                AS org_id,
    SAP_DOCUMENT_TYPE               AS source_detail
FROM COCO_WORKSHOP.SOURCE_DATA.BRONZE_SAP_AP_INVOICES

UNION ALL

-- Oracle
SELECT
    'ORACLE'                        AS source_system,
    INV_ID                          AS invoice_id,
    INV_NUM                         AS invoice_number,
    SUPPLIER_ID                     AS vendor_id,
    SUPPLIER_NAME                   AS vendor_name,
    INV_DATE                        AS invoice_date,
    PAYMENT_DUE_DATE                AS due_date,
    TOTAL_AMOUNT                    AS invoice_amount,
    CURRENCY                        AS currency_code,
    TERMS_CODE                      AS payment_terms,
    PURCHASE_ORDER                  AS po_number,
    DESCRIPTION                     AS description,
    ACCOUNT_CODE                    AS gl_account,
    DEPT_CODE                       AS cost_center,
    CASE STATUS
        WHEN 'VALIDATED' THEN 'APPROVED'
        WHEN 'APPROVED'  THEN 'APPROVED'
        WHEN 'PENDING'   THEN 'PENDING'
        ELSE UPPER(STATUS)
    END                             AS approval_status,
    CREATION_DATE                   AS created_at,
    ORACLE_ORG_ID                   AS org_id,
    ORACLE_SOURCE                   AS source_detail
FROM COCO_WORKSHOP.SOURCE_DATA.BRONZE_ORACLE_AP_INVOICES

UNION ALL

-- Baan (CASE status, raw payment terms, NULL org_id, dedup on INVOICE_REF)
SELECT
    'BAAN'                          AS source_system,
    BAN_INVOICE_ID                  AS invoice_id,
    BAN_INVOICE_REF                 AS invoice_number,
    BAN_VENDOR_CODE                 AS vendor_id,
    BAN_VENDOR_DESC                 AS vendor_name,
    BAN_INV_DATE                    AS invoice_date,
    BAN_PAY_DATE                    AS due_date,
    BAN_AMOUNT                      AS invoice_amount,
    BAN_CURR                        AS currency_code,
    BAN_PAY_TERMS                   AS payment_terms,
    BAN_PO_REF                      AS po_number,
    BAN_LINE_DESC                   AS description,
    BAN_GL_CODE                     AS gl_account,
    BAN_COST_CTR                    AS cost_center,
    CASE BAN_STATUS
        WHEN 'POSTED'   THEN 'APPROVED'
        WHEN 'APPROVED' THEN 'APPROVED'
        WHEN 'PENDING'  THEN 'PENDING'
        ELSE UPPER(BAN_STATUS)
    END                             AS approval_status,
    BAN_CREATED                     AS created_at,
    NULL                            AS org_id,
    NULL                            AS source_detail
FROM COCO_WORKSHOP.SOURCE_DATA.BRONZE_BAAN_AP_INVOICES
QUALIFY ROW_NUMBER() OVER (PARTITION BY BAN_INVOICE_REF ORDER BY BAN_CREATED DESC) = 1

UNION ALL

-- Workday (CASE status, raw payment terms, NULL org_id)
SELECT
    'WORKDAY'                       AS source_system,
    WD_INVOICE_ID                   AS invoice_id,
    WD_INVOICE_NUM                  AS invoice_number,
    WD_SUPPLIER_ID                  AS vendor_id,
    WD_SUPPLIER_NAME                AS vendor_name,
    WD_INVOICE_DATE                 AS invoice_date,
    WD_DUE_DATE                     AS due_date,
    WD_AMOUNT                       AS invoice_amount,
    WD_CURRENCY                     AS currency_code,
    WD_PAY_TERMS                    AS payment_terms,
    WD_PO_NUMBER                    AS po_number,
    WD_MEMO                         AS description,
    WD_LEDGER_ACCOUNT               AS gl_account,
    WD_COST_CENTER                  AS cost_center,
    CASE WD_APPROVAL_STATUS
        WHEN 'Approved'  THEN 'APPROVED'
        WHEN 'In Review' THEN 'PENDING'
        ELSE UPPER(WD_APPROVAL_STATUS)
    END                             AS approval_status,
    WD_CREATED_DATE                 AS created_at,
    NULL                            AS org_id,
    NULL                            AS source_detail
FROM COCO_WORKSHOP.SOURCE_DATA.BRONZE_WORKDAY_AP_INVOICES;
```

---

## 2. How the New Sources Map Into the Common Schema

### Design Principles (from PRD)

- **Silver stores original values** — no currency conversion, no GL cross-mapping, no payment terms normalization
- **Status is the only value transformation** — explicit CASE mappings per BR-001
- **SOURCE_SYSTEM literal** in every branch per BR-007
- **System-specific columns dropped** — BAN_COMPANY and WD_TENANT_ID per BR-008

### Baan IV Mapping

| Pattern | Detail |
|---------|--------|
| Ingestion | Nightly CSV batch → S3 → Bronze (~02:00 UTC) |
| Key columns | BAN_INVOICE_ID (PK), BAN_INVOICE_REF (business key / dedup key) |
| Status mapping | POSTED→APPROVED, APPROVED→APPROVED, PENDING→PENDING |
| Dedup | QUALIFY ROW_NUMBER() OVER (PARTITION BY BAN_INVOICE_REF ORDER BY BAN_CREATED DESC) = 1 |
| Dropped | BAN_COMPANY (was mapped to ORG_ID — now NULL per PRD) |
| Payment terms | Raw pass-through: "N30", "N60" |
| Currencies | EUR, GBP |

### Workday Mapping

| Pattern | Detail |
|---------|--------|
| Ingestion | Hourly via Workday connector |
| Key columns | WD_INVOICE_ID (PK), WD_INVOICE_NUM (business key) |
| Status mapping | Approved→APPROVED, In Review→PENDING |
| Dedup | None required (no known duplicate issue) |
| Dropped | WD_TENANT_ID (was mapped to ORG_ID — now NULL per PRD) |
| Payment terms | Raw pass-through: "Net 30", "Net 60" |
| Currencies | USD (~70%), GBP, EUR |

---

## 3. Assumptions Requiring Engineering Review

| # | Assumption Made | Risk | Recommended Action |
|---|---|---|---|
| 1 | **ORG_ID set to NULL** for Baan/Workday per PRD "DROP" instruction. If downstream Gold queries JOIN on ORG_ID for org-level reporting, those rows will be excluded. | Medium — could silently drop Baan/Workday from org-level reports | Review Gold layer queries that filter on ORG_ID IS NOT NULL |
| 2 | **Payment terms left raw** — Gold layer must handle 4 different formats: SAP="NET30", Oracle="N30", Baan="N30", Workday="Net 30". Gold normalization logic doesn't exist yet. | Low now, high at Gold build time | Confirm Gold normalization is in-scope for current phase |
| 3 | **Oracle VALIDATED→APPROVED** mapping added — the original DT used generic UPPER(STATUS) which would have passed through "VALIDATED" literally. This is now mapped to APPROVED per BR-001. Verify Oracle's "VALIDATED" truly means approved in business context. | Low | Confirm with Oracle team |
| 4 | **Baan cost center format (BC-XX vs BC-XXX)** passed through as-is. Both formats coexist in historical data. No standardization applied. | Low at Silver, potential issue at Gold joins | Document for Gold layer team |
| 5 | **SOURCE_SYSTEM is VARCHAR(7)** — exactly fits "WORKDAY". Any future source with >7 characters will need a schema change. | Low (future concern) | Consider widening to VARCHAR(20) proactively |
| 6 | **Column name kept as DESCRIPTION** (not LINE_DESCRIPTION as PRD states) to avoid breaking downstream consumers. PRD and implementation are intentionally divergent here. | Documentation gap | Update PRD to reflect actual column name, or plan rename with migration |

---

## 4. Validation Queries (All Passing)

### V1: Status Mapping Correctness ✓

```sql
SELECT SOURCE_SYSTEM, APPROVAL_STATUS, COUNT(*) AS cnt
FROM COCO_WORKSHOP.PIPELINE_LAB.SILVER_AP_INVOICES
WHERE SOURCE_SYSTEM IN ('BAAN', 'WORKDAY')
GROUP BY 1, 2 ORDER BY 1, 2;
```

| SOURCE_SYSTEM | APPROVAL_STATUS | CNT |
|---|---|---|
| BAAN | APPROVED | 9 |
| BAAN | PENDING | 1 |
| WORKDAY | APPROVED | 8 |
| WORKDAY | PENDING | 2 |

**Result:** Only APPROVED/PENDING. No POSTED, In Review, or IN REVIEW values.

### V2: Baan Dedup Working ✓

```sql
SELECT INVOICE_NUMBER, COUNT(*) AS cnt
FROM COCO_WORKSHOP.PIPELINE_LAB.SILVER_AP_INVOICES
WHERE SOURCE_SYSTEM = 'BAAN'
GROUP BY INVOICE_NUMBER HAVING cnt > 1;
```

**Result:** 0 rows — no duplicates.

### V3: Payment Terms Stored Raw ✓

```sql
SELECT SOURCE_SYSTEM, PAYMENT_TERMS, COUNT(*) AS cnt
FROM COCO_WORKSHOP.PIPELINE_LAB.SILVER_AP_INVOICES
WHERE SOURCE_SYSTEM IN ('BAAN', 'WORKDAY')
GROUP BY 1, 2 ORDER BY 1, 2;
```

| SOURCE_SYSTEM | PAYMENT_TERMS | CNT |
|---|---|---|
| BAAN | N30 | 7 |
| BAAN | N60 | 3 |
| WORKDAY | Net 30 | 8 |
| WORKDAY | Net 60 | 2 |

**Result:** Raw values preserved. No normalization applied.

### V4: ORG_ID NULL for Baan/Workday ✓

```sql
SELECT SOURCE_SYSTEM, COUNT(*) AS total, COUNT(ORG_ID) AS non_null_org
FROM COCO_WORKSHOP.PIPELINE_LAB.SILVER_AP_INVOICES
GROUP BY 1 ORDER BY 1;
```

| SOURCE_SYSTEM | TOTAL | NON_NULL_ORG |
|---|---|---|
| BAAN | 10 | 0 |
| ORACLE | 15 | 15 |
| SAP | 15 | 15 |
| WORKDAY | 10 | 0 |

**Result:** Baan/Workday = 0 non-null. SAP/Oracle retain org values.

### V5: Row Counts by Source ✓

| SOURCE_SYSTEM | ROW_COUNT |
|---|---|
| BAAN | 10 |
| ORACLE | 15 |
| SAP | 15 |
| WORKDAY | 10 |

**Total:** 50 rows across 4 sources.

### V6: Required Fields Not NULL ✓

```sql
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
```

**Result:** All NULL counts = 0 for both sources. All required fields populated.
