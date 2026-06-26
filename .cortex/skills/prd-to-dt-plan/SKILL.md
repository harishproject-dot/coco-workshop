---
name: prd-to-dt-plan
description: "Analyze PRD/business requirements files (XLSX) and produce a structured implementation plan for a target Snowflake Dynamic Table. Use when: onboarding new sources, reviewing business rules for DT changes, planning Silver/Gold layer updates from PRD documents. Triggers: PRD, business requirements, source onboarding, dynamic table plan, DT plan."
---

# PRD to Dynamic Table Plan

Parses business-requirements documents and maps them to concrete changes for a target Dynamic Table, surfacing every ambiguity rather than guessing.

## Inputs

| Parameter | Required | Description |
|-----------|----------|-------------|
| `prd_path` | Yes | Path to the XLSX file containing business requirements |
| `target_dynamic_table` | Yes | Fully qualified Snowflake DT name (e.g., `DB.SCHEMA.SILVER_AP_INVOICES`) |

## Workflow

### Step 1: Parse PRD

Run the XLSX parser to extract structured content:

```bash
# Preferred (if uv is available):
uv run --with openpyxl python .cortex/skills/prd-to-dt-plan/scripts/parse_prd.py --file <prd_path>
# Fallback:
pip install -q openpyxl && python3 .cortex/skills/prd-to-dt-plan/scripts/parse_prd.py --file <prd_path>
```

Review the parsed output. Confirm sheets and headers look correct.

**STOP**: Present parsed sheet names and row counts to the user. Confirm the right data was captured before proceeding.

### Step 2: Catalog Extraction

From the parsed content, identify and categorize:

1. **New source systems** — name, platform, region, ingestion pattern, approval status
2. **New or changed fields** — field name, source(s), data type, any noted transformations
3. **Business rules** — ID, category, description, which layer they apply to (Bronze/Silver/Gold)
4. **Status mappings** — source-specific values mapped to standard values
5. **Deduplication logic** — any noted duplicate-handling rules
6. **Normalization rules** — formatting, naming, or value standardization

### Step 3: Map to Target DT

Fetch the current schema of the target Dynamic Table:

```sql
DESCRIBE DYNAMIC TABLE <target_dynamic_table>;
```

Compare extracted requirements against the current schema:
- Which new fields need to be added?
- Which existing fields have new mapping/transform requirements?
- Which UNION ALL branches need to be added for new sources?
- Are there new QUALIFY, CASE, or WHERE clauses implied?

### Step 4: Surface Ambiguities

**This is the most important step.** For every item where:
- The PRD is vague or contradictory
- A decision is marked as pending/TBD
- A rule references data outside the target layer's scope
- Format inconsistencies exist across sources with no stated resolution
- A "should" appears without a confirmed "will"

Add it to the Open Questions section. **Never guess. Never assume. Always ask.**

**STOP**: Present the ambiguities list. User must resolve or explicitly defer each item before proceeding to the plan.

### Step 5: Produce Implementation Plan

Generate the final structured output (see Output section below). Only include items that are confirmed — deferred questions go into a "Deferred / Phase 2" appendix.

**STOP**: Present the complete plan for user approval before any implementation begins.

## Best Practices

- **Never guess a mapping** — if the PRD doesn't explicitly state how a value maps, add it to Open Questions
- **Always check current schema** — run DESCRIBE on the target DT before proposing changes
- **Flag cross-layer dependencies** — if a rule requires data from another layer (e.g., FX rates at Gold), call it out
- **Preserve source fidelity at Silver** — Silver stores original values; transformations belong at Gold unless explicitly stated otherwise
- **Call out format inconsistencies** — don't silently pick one source's format as canonical
- **One source of truth per rule** — if the PRD contradicts itself, flag it; don't pick a winner

## Output

Always return this exact structure:

```markdown
## 1. New Source Systems

| Source | Platform | Region | Ingestion Pattern | Status |
|--------|----------|--------|-------------------|--------|

## 2. Field & Schema Changes

| Field | Source(s) | Type | Mapping/Transform | DT Impact (ADD/MODIFY/NONE) |
|-------|-----------|------|-------------------|------------------------------|

## 3. Business Rules Affecting the Target DT

| Rule ID | Category | Summary | Implementation Layer |
|---------|----------|---------|---------------------|

## 4. Assumptions & Open Questions

| # | Item | Why It Matters | Suggested Owner |
|---|------|----------------|-----------------|

## 5. Recommended Implementation Steps

Ordered list of concrete changes to the DT definition, with dependencies noted.

## 6. Deferred / Phase 2

Items explicitly deferred by the user during Step 4.
```

## Stopping Points

- After Step 1: Confirm parsed content is correct
- After Step 4: User resolves or defers each open question
- After Step 5: User approves plan before implementation

## Example Usage

**User prompt:**
> Here's our updated PRD for AP invoices. Analyze it against DEMO_DB.SILVER.SILVER_AP_INVOICES.

**Inputs:**
- `prd_path`: `./requirements/ap_invoices_q3.xlsx`
- `target_dynamic_table`: `DEMO_DB.SILVER.SILVER_AP_INVOICES`

**Expected output:** A structured plan identifying Baan IV and Workday Financial Management as new sources, status normalization CASE statements (POSTED→APPROVED, In Review→PENDING), Baan dedup via QUALIFY, SOURCE_SYSTEM literals for new UNION ALL branches, and open questions around payment terms normalization layer and cost center format standardization.
