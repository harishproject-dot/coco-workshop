-- =============================================================================
-- SILVER_AP_INVOICES — PRD-Conformant Update
-- =============================================================================
-- PRD Sources:
--   sample_business_requirements_source_onboarding.csv
--   sample_business_requirements_column_mapping.csv
--   sample_business_requirements_business_rules.csv
--
-- Changes from prior version:
--   1. Baan: CASE status mapping (POSTED→APPROVED, PENDING→PENDING)
--   2. Workday: CASE status mapping (Approved→APPROVED, In Review→PENDING)
--   3. Oracle: CASE status mapping (VALIDATED→APPROVED)
--   4. Baan/Workday: Payment terms stored raw (no normalization at Silver)
--   5. Baan/Workday: ORG_ID set to NULL (system-specific columns dropped per BR-008)
--   6. Baan: Dedup via QUALIFY on BAN_INVOICE_REF per BR-003
-- =============================================================================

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


-- =============================================================================
-- VALIDATION QUERIES
-- =============================================================================

-- V1: Status mapping — only APPROVED or PENDING for Baan/Workday
SELECT SOURCE_SYSTEM, APPROVAL_STATUS, COUNT(*) AS cnt
FROM COCO_WORKSHOP.PIPELINE_LAB.SILVER_AP_INVOICES
WHERE SOURCE_SYSTEM IN ('BAAN', 'WORKDAY')
GROUP BY 1, 2
ORDER BY 1, 2;

-- V2: Baan dedup — no duplicate INVOICE_NUMBERs
SELECT INVOICE_NUMBER, COUNT(*) AS cnt
FROM COCO_WORKSHOP.PIPELINE_LAB.SILVER_AP_INVOICES
WHERE SOURCE_SYSTEM = 'BAAN'
GROUP BY INVOICE_NUMBER
HAVING cnt > 1;

-- V3: Payment terms stored raw (not normalized)
SELECT SOURCE_SYSTEM, PAYMENT_TERMS, COUNT(*) AS cnt
FROM COCO_WORKSHOP.PIPELINE_LAB.SILVER_AP_INVOICES
WHERE SOURCE_SYSTEM IN ('BAAN', 'WORKDAY')
GROUP BY 1, 2
ORDER BY 1, 2;

-- V4: ORG_ID is NULL for Baan/Workday, populated for SAP/Oracle
SELECT SOURCE_SYSTEM, COUNT(*) AS total, COUNT(ORG_ID) AS non_null_org
FROM COCO_WORKSHOP.PIPELINE_LAB.SILVER_AP_INVOICES
GROUP BY 1
ORDER BY 1;

-- V5: Row count sanity check
SELECT SOURCE_SYSTEM, COUNT(*) AS row_count
FROM COCO_WORKSHOP.PIPELINE_LAB.SILVER_AP_INVOICES
GROUP BY 1
ORDER BY 1;

-- V6: Required fields NOT NULL for new sources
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
