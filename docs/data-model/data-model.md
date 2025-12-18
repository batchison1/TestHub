# TestHub Pro Data Model

## Document Information
| Field | Value |
|-------|-------|
| Version | 1.0 |
| Date | December 2025 |
| Status | Draft |
| Author | Data Architecture Team |

---

## Table of Contents
1. [Overview](#1-overview)
2. [Entity Relationship Diagram](#2-entity-relationship-diagram)
3. [Core Domain Entities](#3-core-domain-entities)
4. [Test Management Entities](#4-test-management-entities)
5. [Requirements Management Entities](#5-requirements-management-entities)
6. [Defect Management Entities](#6-defect-management-entities)
7. [Supporting Entities](#7-supporting-entities)
8. [Audit and Security Entities](#8-audit-and-security-entities)
9. [Integration Entities](#9-integration-entities)
10. [Indexes and Performance Considerations](#10-indexes-and-performance-considerations)

---

## 1. Overview

### 1.1 Design Principles

This data model is designed to support the TestHub Pro platform with the following principles:

- **Multi-tenancy**: Support for multiple organizations with data isolation
- **Scalability**: Designed to handle millions of test artifacts (NFR-S-002)
- **Traceability**: Full bi-directional linking between requirements, test cases, and defects (BR-002)
- **Flexibility**: Custom fields and configurable workflows (FR-TC-008, FR-DM-002)
- **Auditability**: Complete audit trail for compliance (SOC 2, ISO 27001, GDPR)
- **Version Control**: Historical tracking of test case changes (FR-TC-004)

### 1.2 Database Technology

- **Primary Database**: PostgreSQL 15+
- **Search Engine**: Elasticsearch (for full-text search)
- **Caching Layer**: Redis (for session and performance)

### 1.3 Naming Conventions

- Tables: `snake_case`, plural (e.g., `test_cases`)
- Primary Keys: `id` (UUID)
- Foreign Keys: `{referenced_table_singular}_id`
- Timestamps: `created_at`, `updated_at`, `deleted_at`
- Soft Delete: All entities support soft deletion via `deleted_at`

---

## 2. Entity Relationship Diagram

```
┌─────────────────────────────────────────────────────────────────────────────────────┐
│                              TESTHUB PRO DATA MODEL                                  │
└─────────────────────────────────────────────────────────────────────────────────────┘

                                    CORE DOMAIN
┌──────────────┐     ┌──────────────┐     ┌──────────────┐     ┌──────────────┐
│ Organization │────<│   Project    │────<│  ProjectUser │>────│     User     │
└──────────────┘     └──────────────┘     └──────────────┘     └──────────────┘
                            │                                         │
                            │                                         │
                     ┌──────┴──────┐                           ┌──────┴──────┐
                     │             │                           │             │
                     ▼             ▼                           ▼             ▼
              ┌──────────┐  ┌──────────┐                ┌──────────┐  ┌──────────┐
              │  Folder  │  │ CustomFld│                │   Role   │  │ UserRole │
              └──────────┘  └──────────┘                └──────────┘  └──────────┘

                              TEST MANAGEMENT
┌──────────────┐     ┌──────────────┐     ┌──────────────┐     ┌──────────────┐
│  Test Case   │────<│  Test Step   │     │  Test Plan   │────<│  Test Suite  │
│  (versioned) │     │  (reusable)  │     └──────────────┘     └──────────────┘
└──────────────┘     └──────────────┘            │                    │
       │                    │                    │                    │
       │                    │                    ▼                    ▼
       │                    │           ┌──────────────┐     ┌──────────────┐
       │                    │           │   Test Run   │────<│TestSuiteCase │
       │                    │           └──────────────┘     └──────────────┘
       │                    │                    │
       ▼                    ▼                    ▼
┌──────────────┐     ┌──────────────┐     ┌──────────────┐
│TestCaseStep  │     │SharedStepUse │     │ Execution    │────>┌──────────────┐
└──────────────┘     └──────────────┘     │   Result     │     │  StepResult  │
                                          └──────────────┘     └──────────────┘

                           REQUIREMENTS & DEFECTS
┌──────────────┐     ┌──────────────┐     ┌──────────────┐
│ Requirement  │────<│RequirementTC │>────│  Test Case   │
│ (hierarchical│     └──────────────┘     └──────────────┘
└──────────────┘                                 │
       │                                         │
       ▼                                         ▼
┌──────────────┐     ┌──────────────┐     ┌──────────────┐
│    Defect    │────<│  DefectLink  │>────│  StepResult  │
│  (workflow)  │     └──────────────┘     └──────────────┘
└──────────────┘

                              SUPPORTING
┌──────────────┐     ┌──────────────┐     ┌──────────────┐     ┌──────────────┐
│  Attachment  │     │   Comment    │     │     Tag      │     │  AuditLog    │
└──────────────┘     └──────────────┘     └──────────────┘     └──────────────┘
```

---

## 3. Core Domain Entities

### 3.1 Organizations

Represents a tenant in the multi-tenant system.

```sql
CREATE TABLE organizations (
    id                  UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    name                VARCHAR(255) NOT NULL,
    slug                VARCHAR(100) NOT NULL UNIQUE,
    description         TEXT,
    logo_url            VARCHAR(500),

    -- Subscription & Limits
    subscription_tier   VARCHAR(50) NOT NULL DEFAULT 'free',
    max_users           INTEGER DEFAULT 5,
    max_projects        INTEGER DEFAULT 3,
    storage_limit_gb    INTEGER DEFAULT 10,

    -- Settings (JSON for flexibility)
    settings            JSONB DEFAULT '{}',

    -- Status
    status              VARCHAR(20) NOT NULL DEFAULT 'active',

    -- Timestamps
    created_at          TIMESTAMP WITH TIME ZONE DEFAULT CURRENT_TIMESTAMP,
    updated_at          TIMESTAMP WITH TIME ZONE DEFAULT CURRENT_TIMESTAMP,
    deleted_at          TIMESTAMP WITH TIME ZONE,

    CONSTRAINT chk_org_status CHECK (status IN ('active', 'suspended', 'cancelled'))
);

CREATE INDEX idx_organizations_slug ON organizations(slug) WHERE deleted_at IS NULL;
CREATE INDEX idx_organizations_status ON organizations(status) WHERE deleted_at IS NULL;
```

### 3.2 Users

User accounts with authentication information.

```sql
CREATE TABLE users (
    id                  UUID PRIMARY KEY DEFAULT gen_random_uuid(),

    -- Identity
    email               VARCHAR(255) NOT NULL UNIQUE,
    username            VARCHAR(100),
    first_name          VARCHAR(100),
    last_name           VARCHAR(100),
    display_name        VARCHAR(200),
    avatar_url          VARCHAR(500),

    -- Authentication
    password_hash       VARCHAR(255),
    auth_provider       VARCHAR(50) DEFAULT 'local',
    external_id         VARCHAR(255),
    mfa_enabled         BOOLEAN DEFAULT FALSE,
    mfa_secret          VARCHAR(255),

    -- Contact
    phone               VARCHAR(50),
    timezone            VARCHAR(50) DEFAULT 'UTC',
    locale              VARCHAR(10) DEFAULT 'en-US',

    -- Status
    status              VARCHAR(20) NOT NULL DEFAULT 'active',
    email_verified      BOOLEAN DEFAULT FALSE,
    last_login_at       TIMESTAMP WITH TIME ZONE,

    -- Timestamps
    created_at          TIMESTAMP WITH TIME ZONE DEFAULT CURRENT_TIMESTAMP,
    updated_at          TIMESTAMP WITH TIME ZONE DEFAULT CURRENT_TIMESTAMP,
    deleted_at          TIMESTAMP WITH TIME ZONE,

    CONSTRAINT chk_user_status CHECK (status IN ('active', 'inactive', 'suspended', 'pending'))
);

CREATE INDEX idx_users_email ON users(email) WHERE deleted_at IS NULL;
CREATE INDEX idx_users_status ON users(status) WHERE deleted_at IS NULL;
CREATE INDEX idx_users_external_id ON users(auth_provider, external_id) WHERE deleted_at IS NULL;
```

### 3.3 Projects

Projects are the primary organizational unit for test management.

```sql
CREATE TABLE projects (
    id                  UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    organization_id     UUID NOT NULL REFERENCES organizations(id),

    -- Identity
    name                VARCHAR(255) NOT NULL,
    key                 VARCHAR(20) NOT NULL,
    description         TEXT,

    -- Configuration
    default_assignee_id UUID REFERENCES users(id),
    lead_id             UUID REFERENCES users(id),

    -- Settings
    settings            JSONB DEFAULT '{}',

    -- Status
    status              VARCHAR(20) NOT NULL DEFAULT 'active',

    -- Timestamps
    created_at          TIMESTAMP WITH TIME ZONE DEFAULT CURRENT_TIMESTAMP,
    updated_at          TIMESTAMP WITH TIME ZONE DEFAULT CURRENT_TIMESTAMP,
    deleted_at          TIMESTAMP WITH TIME ZONE,

    CONSTRAINT uq_project_org_key UNIQUE (organization_id, key),
    CONSTRAINT chk_project_status CHECK (status IN ('active', 'archived', 'deleted'))
);

CREATE INDEX idx_projects_org ON projects(organization_id) WHERE deleted_at IS NULL;
CREATE INDEX idx_projects_key ON projects(organization_id, key) WHERE deleted_at IS NULL;
```

### 3.4 Roles

System and project-level roles for RBAC.

```sql
CREATE TABLE roles (
    id                  UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    organization_id     UUID REFERENCES organizations(id),

    -- Identity
    name                VARCHAR(100) NOT NULL,
    description         TEXT,

    -- Type
    role_type           VARCHAR(20) NOT NULL DEFAULT 'project',
    is_system_role      BOOLEAN DEFAULT FALSE,

    -- Permissions (JSON array of permission codes)
    permissions         JSONB NOT NULL DEFAULT '[]',

    -- Timestamps
    created_at          TIMESTAMP WITH TIME ZONE DEFAULT CURRENT_TIMESTAMP,
    updated_at          TIMESTAMP WITH TIME ZONE DEFAULT CURRENT_TIMESTAMP,
    deleted_at          TIMESTAMP WITH TIME ZONE,

    CONSTRAINT chk_role_type CHECK (role_type IN ('system', 'organization', 'project'))
);

CREATE INDEX idx_roles_org ON roles(organization_id) WHERE deleted_at IS NULL;
```

### 3.5 User Roles & Project Membership

```sql
-- Organization membership
CREATE TABLE organization_users (
    id                  UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    organization_id     UUID NOT NULL REFERENCES organizations(id),
    user_id             UUID NOT NULL REFERENCES users(id),
    role_id             UUID NOT NULL REFERENCES roles(id),

    -- Status
    status              VARCHAR(20) NOT NULL DEFAULT 'active',
    invited_by          UUID REFERENCES users(id),
    invited_at          TIMESTAMP WITH TIME ZONE,
    joined_at           TIMESTAMP WITH TIME ZONE,

    -- Timestamps
    created_at          TIMESTAMP WITH TIME ZONE DEFAULT CURRENT_TIMESTAMP,
    updated_at          TIMESTAMP WITH TIME ZONE DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT uq_org_user UNIQUE (organization_id, user_id)
);

-- Project membership
CREATE TABLE project_users (
    id                  UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    project_id          UUID NOT NULL REFERENCES projects(id),
    user_id             UUID NOT NULL REFERENCES users(id),
    role_id             UUID NOT NULL REFERENCES roles(id),

    -- Notification preferences
    notification_settings JSONB DEFAULT '{}',

    -- Timestamps
    created_at          TIMESTAMP WITH TIME ZONE DEFAULT CURRENT_TIMESTAMP,
    updated_at          TIMESTAMP WITH TIME ZONE DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT uq_project_user UNIQUE (project_id, user_id)
);

CREATE INDEX idx_project_users_project ON project_users(project_id);
CREATE INDEX idx_project_users_user ON project_users(user_id);
```

### 3.6 Folders

Hierarchical folder structure for organizing test cases and requirements.

```sql
CREATE TABLE folders (
    id                  UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    project_id          UUID NOT NULL REFERENCES projects(id),
    parent_id           UUID REFERENCES folders(id),

    -- Identity
    name                VARCHAR(255) NOT NULL,
    description         TEXT,

    -- Type
    folder_type         VARCHAR(50) NOT NULL,

    -- Ordering
    sort_order          INTEGER DEFAULT 0,

    -- Path (materialized path for efficient queries)
    path                VARCHAR(1000),
    depth               INTEGER DEFAULT 0,

    -- Timestamps
    created_at          TIMESTAMP WITH TIME ZONE DEFAULT CURRENT_TIMESTAMP,
    updated_at          TIMESTAMP WITH TIME ZONE DEFAULT CURRENT_TIMESTAMP,
    deleted_at          TIMESTAMP WITH TIME ZONE,

    CONSTRAINT chk_folder_type CHECK (folder_type IN ('test_cases', 'requirements', 'test_plans'))
);

CREATE INDEX idx_folders_project ON folders(project_id) WHERE deleted_at IS NULL;
CREATE INDEX idx_folders_parent ON folders(parent_id) WHERE deleted_at IS NULL;
CREATE INDEX idx_folders_path ON folders(path) WHERE deleted_at IS NULL;
```

---

## 4. Test Management Entities

### 4.1 Test Cases

Core entity for test case management with versioning support (FR-TC-001 through FR-TC-008).

```sql
CREATE TABLE test_cases (
    id                  UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    project_id          UUID NOT NULL REFERENCES projects(id),
    folder_id           UUID REFERENCES folders(id),

    -- Identity
    key                 VARCHAR(50) NOT NULL,
    title               VARCHAR(500) NOT NULL,

    -- Content
    description         TEXT,
    preconditions       TEXT,
    postconditions      TEXT,

    -- Classification
    priority            VARCHAR(20) DEFAULT 'medium',
    test_type           VARCHAR(50) DEFAULT 'manual',
    status              VARCHAR(50) DEFAULT 'draft',

    -- Ownership
    created_by          UUID NOT NULL REFERENCES users(id),
    owner_id            UUID REFERENCES users(id),

    -- Versioning
    version             INTEGER NOT NULL DEFAULT 1,
    is_latest           BOOLEAN DEFAULT TRUE,
    base_version_id     UUID REFERENCES test_cases(id),

    -- Time estimates
    estimated_time_mins INTEGER,

    -- Automation
    is_automated        BOOLEAN DEFAULT FALSE,
    automation_id       VARCHAR(255),

    -- Timestamps
    created_at          TIMESTAMP WITH TIME ZONE DEFAULT CURRENT_TIMESTAMP,
    updated_at          TIMESTAMP WITH TIME ZONE DEFAULT CURRENT_TIMESTAMP,
    deleted_at          TIMESTAMP WITH TIME ZONE,

    CONSTRAINT uq_test_case_project_key_version UNIQUE (project_id, key, version),
    CONSTRAINT chk_tc_priority CHECK (priority IN ('critical', 'high', 'medium', 'low')),
    CONSTRAINT chk_tc_status CHECK (status IN ('draft', 'ready', 'approved', 'deprecated', 'archived'))
);

CREATE INDEX idx_test_cases_project ON test_cases(project_id) WHERE deleted_at IS NULL;
CREATE INDEX idx_test_cases_folder ON test_cases(folder_id) WHERE deleted_at IS NULL;
CREATE INDEX idx_test_cases_key ON test_cases(project_id, key) WHERE deleted_at IS NULL AND is_latest = TRUE;
CREATE INDEX idx_test_cases_status ON test_cases(project_id, status) WHERE deleted_at IS NULL;
CREATE INDEX idx_test_cases_owner ON test_cases(owner_id) WHERE deleted_at IS NULL;
```

### 4.2 Shared Test Steps (Reusable Steps)

Reusable test steps that can be shared across multiple test cases (FR-TC-003).

```sql
CREATE TABLE shared_steps (
    id                  UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    project_id          UUID NOT NULL REFERENCES projects(id),

    -- Identity
    name                VARCHAR(255) NOT NULL,
    description         TEXT,

    -- Ownership
    created_by          UUID NOT NULL REFERENCES users(id),

    -- Versioning
    version             INTEGER NOT NULL DEFAULT 1,
    is_latest           BOOLEAN DEFAULT TRUE,

    -- Timestamps
    created_at          TIMESTAMP WITH TIME ZONE DEFAULT CURRENT_TIMESTAMP,
    updated_at          TIMESTAMP WITH TIME ZONE DEFAULT CURRENT_TIMESTAMP,
    deleted_at          TIMESTAMP WITH TIME ZONE
);

CREATE INDEX idx_shared_steps_project ON shared_steps(project_id) WHERE deleted_at IS NULL;
```

### 4.3 Test Case Steps

Individual steps within a test case or shared step group.

```sql
CREATE TABLE test_case_steps (
    id                  UUID PRIMARY KEY DEFAULT gen_random_uuid(),

    -- Parent (either test_case or shared_step, not both)
    test_case_id        UUID REFERENCES test_cases(id),
    shared_step_id      UUID REFERENCES shared_steps(id),

    -- For referencing shared steps within a test case
    referenced_shared_step_id UUID REFERENCES shared_steps(id),

    -- Step details
    step_number         INTEGER NOT NULL,
    action              TEXT NOT NULL,
    expected_result     TEXT,
    test_data           TEXT,

    -- Timestamps
    created_at          TIMESTAMP WITH TIME ZONE DEFAULT CURRENT_TIMESTAMP,
    updated_at          TIMESTAMP WITH TIME ZONE DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT chk_step_parent CHECK (
        (test_case_id IS NOT NULL AND shared_step_id IS NULL) OR
        (test_case_id IS NULL AND shared_step_id IS NOT NULL)
    )
);

CREATE INDEX idx_tc_steps_test_case ON test_case_steps(test_case_id);
CREATE INDEX idx_tc_steps_shared ON test_case_steps(shared_step_id);
```

### 4.4 Test Plans

Test plans for organizing test execution cycles (FR-TP-001 through FR-TP-006).

```sql
CREATE TABLE test_plans (
    id                  UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    project_id          UUID NOT NULL REFERENCES projects(id),

    -- Identity
    name                VARCHAR(255) NOT NULL,
    description         TEXT,

    -- Scope
    objectives          TEXT,
    scope               TEXT,

    -- Schedule
    planned_start_date  DATE,
    planned_end_date    DATE,
    actual_start_date   DATE,
    actual_end_date     DATE,

    -- Entry/Exit Criteria (FR-TP-005)
    entry_criteria      TEXT,
    exit_criteria       TEXT,

    -- Status
    status              VARCHAR(50) DEFAULT 'draft',

    -- Ownership
    created_by          UUID NOT NULL REFERENCES users(id),
    owner_id            UUID REFERENCES users(id),

    -- Template support (FR-TP-004)
    is_template         BOOLEAN DEFAULT FALSE,
    template_id         UUID REFERENCES test_plans(id),

    -- Timestamps
    created_at          TIMESTAMP WITH TIME ZONE DEFAULT CURRENT_TIMESTAMP,
    updated_at          TIMESTAMP WITH TIME ZONE DEFAULT CURRENT_TIMESTAMP,
    deleted_at          TIMESTAMP WITH TIME ZONE,

    CONSTRAINT chk_tp_status CHECK (status IN ('draft', 'active', 'completed', 'cancelled', 'archived'))
);

CREATE INDEX idx_test_plans_project ON test_plans(project_id) WHERE deleted_at IS NULL;
CREATE INDEX idx_test_plans_status ON test_plans(project_id, status) WHERE deleted_at IS NULL;
```

### 4.5 Test Suites

Grouping of test cases within a test plan (FR-TP-002).

```sql
CREATE TABLE test_suites (
    id                  UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    test_plan_id        UUID NOT NULL REFERENCES test_plans(id),
    parent_suite_id     UUID REFERENCES test_suites(id),

    -- Identity
    name                VARCHAR(255) NOT NULL,
    description         TEXT,

    -- Ordering
    sort_order          INTEGER DEFAULT 0,

    -- Timestamps
    created_at          TIMESTAMP WITH TIME ZONE DEFAULT CURRENT_TIMESTAMP,
    updated_at          TIMESTAMP WITH TIME ZONE DEFAULT CURRENT_TIMESTAMP,
    deleted_at          TIMESTAMP WITH TIME ZONE
);

CREATE INDEX idx_test_suites_plan ON test_suites(test_plan_id) WHERE deleted_at IS NULL;
```

### 4.6 Test Suite Cases

Junction table linking test cases to test suites with assignment info (FR-TP-003).

```sql
CREATE TABLE test_suite_cases (
    id                  UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    test_suite_id       UUID NOT NULL REFERENCES test_suites(id),
    test_case_id        UUID NOT NULL REFERENCES test_cases(id),

    -- Assignment
    assigned_to         UUID REFERENCES users(id),
    due_date            DATE,

    -- Ordering
    sort_order          INTEGER DEFAULT 0,

    -- Status override
    status              VARCHAR(50) DEFAULT 'pending',

    -- Timestamps
    created_at          TIMESTAMP WITH TIME ZONE DEFAULT CURRENT_TIMESTAMP,
    updated_at          TIMESTAMP WITH TIME ZONE DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT uq_suite_case UNIQUE (test_suite_id, test_case_id)
);

CREATE INDEX idx_suite_cases_suite ON test_suite_cases(test_suite_id);
CREATE INDEX idx_suite_cases_case ON test_suite_cases(test_case_id);
CREATE INDEX idx_suite_cases_assigned ON test_suite_cases(assigned_to);
```

### 4.7 Test Runs

A specific execution cycle of a test plan (FR-TE-001 through FR-TE-007).

```sql
CREATE TABLE test_runs (
    id                  UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    project_id          UUID NOT NULL REFERENCES projects(id),
    test_plan_id        UUID REFERENCES test_plans(id),

    -- Identity
    name                VARCHAR(255) NOT NULL,
    description         TEXT,

    -- Run configuration
    environment         VARCHAR(100),
    build_number        VARCHAR(100),

    -- Schedule
    started_at          TIMESTAMP WITH TIME ZONE,
    completed_at        TIMESTAMP WITH TIME ZONE,

    -- Status
    status              VARCHAR(50) DEFAULT 'not_started',

    -- Ownership
    created_by          UUID NOT NULL REFERENCES users(id),

    -- Summary (denormalized for performance)
    total_cases         INTEGER DEFAULT 0,
    passed_count        INTEGER DEFAULT 0,
    failed_count        INTEGER DEFAULT 0,
    blocked_count       INTEGER DEFAULT 0,
    skipped_count       INTEGER DEFAULT 0,

    -- Timestamps
    created_at          TIMESTAMP WITH TIME ZONE DEFAULT CURRENT_TIMESTAMP,
    updated_at          TIMESTAMP WITH TIME ZONE DEFAULT CURRENT_TIMESTAMP,
    deleted_at          TIMESTAMP WITH TIME ZONE,

    CONSTRAINT chk_run_status CHECK (status IN ('not_started', 'in_progress', 'completed', 'aborted'))
);

CREATE INDEX idx_test_runs_project ON test_runs(project_id) WHERE deleted_at IS NULL;
CREATE INDEX idx_test_runs_plan ON test_runs(test_plan_id) WHERE deleted_at IS NULL;
CREATE INDEX idx_test_runs_status ON test_runs(project_id, status) WHERE deleted_at IS NULL;
```

### 4.8 Execution Results

Results of executing a test case within a test run.

```sql
CREATE TABLE execution_results (
    id                  UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    test_run_id         UUID NOT NULL REFERENCES test_runs(id),
    test_case_id        UUID NOT NULL REFERENCES test_cases(id),
    test_suite_case_id  UUID REFERENCES test_suite_cases(id),

    -- Execution details
    status              VARCHAR(50) NOT NULL DEFAULT 'not_executed',
    executed_by         UUID REFERENCES users(id),
    executed_at         TIMESTAMP WITH TIME ZONE,

    -- Results
    actual_result       TEXT,
    comments            TEXT,
    duration_seconds    INTEGER,

    -- For re-execution tracking (FR-TE-005)
    execution_number    INTEGER DEFAULT 1,

    -- Automation details (FR-AI-005)
    is_automated        BOOLEAN DEFAULT FALSE,
    automation_log      TEXT,

    -- Timestamps
    created_at          TIMESTAMP WITH TIME ZONE DEFAULT CURRENT_TIMESTAMP,
    updated_at          TIMESTAMP WITH TIME ZONE DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT chk_exec_status CHECK (status IN ('not_executed', 'passed', 'failed', 'blocked', 'skipped', 'in_progress'))
);

CREATE INDEX idx_exec_results_run ON execution_results(test_run_id);
CREATE INDEX idx_exec_results_case ON execution_results(test_case_id);
CREATE INDEX idx_exec_results_status ON execution_results(test_run_id, status);
```

### 4.9 Step Results

Granular results for each step within a test execution.

```sql
CREATE TABLE step_results (
    id                  UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    execution_result_id UUID NOT NULL REFERENCES execution_results(id),
    test_case_step_id   UUID NOT NULL REFERENCES test_case_steps(id),

    -- Results
    status              VARCHAR(50) NOT NULL DEFAULT 'not_executed',
    actual_result       TEXT,
    comments            TEXT,

    -- Timing
    executed_at         TIMESTAMP WITH TIME ZONE,
    duration_seconds    INTEGER,

    -- Timestamps
    created_at          TIMESTAMP WITH TIME ZONE DEFAULT CURRENT_TIMESTAMP,
    updated_at          TIMESTAMP WITH TIME ZONE DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT chk_step_status CHECK (status IN ('not_executed', 'passed', 'failed', 'blocked', 'skipped'))
);

CREATE INDEX idx_step_results_exec ON step_results(execution_result_id);
```

### 4.10 Test Data Sets

Data-driven testing support (FR-TC-006).

```sql
CREATE TABLE test_data_sets (
    id                  UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    project_id          UUID NOT NULL REFERENCES projects(id),

    -- Identity
    name                VARCHAR(255) NOT NULL,
    description         TEXT,

    -- Schema definition (column names and types)
    schema              JSONB NOT NULL DEFAULT '[]',

    -- Ownership
    created_by          UUID NOT NULL REFERENCES users(id),

    -- Timestamps
    created_at          TIMESTAMP WITH TIME ZONE DEFAULT CURRENT_TIMESTAMP,
    updated_at          TIMESTAMP WITH TIME ZONE DEFAULT CURRENT_TIMESTAMP,
    deleted_at          TIMESTAMP WITH TIME ZONE
);

CREATE TABLE test_data_rows (
    id                  UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    test_data_set_id    UUID NOT NULL REFERENCES test_data_sets(id),

    -- Row data (JSON object matching schema)
    data                JSONB NOT NULL,

    -- Ordering
    row_number          INTEGER NOT NULL,

    -- Timestamps
    created_at          TIMESTAMP WITH TIME ZONE DEFAULT CURRENT_TIMESTAMP,
    updated_at          TIMESTAMP WITH TIME ZONE DEFAULT CURRENT_TIMESTAMP
);

-- Link test cases to data sets
CREATE TABLE test_case_data_sets (
    id                  UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    test_case_id        UUID NOT NULL REFERENCES test_cases(id),
    test_data_set_id    UUID NOT NULL REFERENCES test_data_sets(id),

    created_at          TIMESTAMP WITH TIME ZONE DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT uq_tc_data_set UNIQUE (test_case_id, test_data_set_id)
);

CREATE INDEX idx_test_data_rows_set ON test_data_rows(test_data_set_id);
```

---

## 5. Requirements Management Entities

### 5.1 Requirements

Hierarchical requirements with traceability support (FR-RM-001 through FR-RM-005).

```sql
CREATE TABLE requirements (
    id                  UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    project_id          UUID NOT NULL REFERENCES projects(id),
    folder_id           UUID REFERENCES folders(id),
    parent_id           UUID REFERENCES requirements(id),

    -- Identity
    key                 VARCHAR(50) NOT NULL,
    title               VARCHAR(500) NOT NULL,
    description         TEXT,

    -- Classification
    requirement_type    VARCHAR(50) DEFAULT 'functional',
    priority            VARCHAR(20) DEFAULT 'medium',
    status              VARCHAR(50) DEFAULT 'draft',

    -- External reference (for imported requirements)
    external_id         VARCHAR(255),
    external_source     VARCHAR(100),
    external_url        VARCHAR(500),

    -- Ownership
    created_by          UUID NOT NULL REFERENCES users(id),
    owner_id            UUID REFERENCES users(id),

    -- Hierarchy (materialized path)
    path                VARCHAR(1000),
    depth               INTEGER DEFAULT 0,

    -- Timestamps
    created_at          TIMESTAMP WITH TIME ZONE DEFAULT CURRENT_TIMESTAMP,
    updated_at          TIMESTAMP WITH TIME ZONE DEFAULT CURRENT_TIMESTAMP,
    deleted_at          TIMESTAMP WITH TIME ZONE,

    CONSTRAINT uq_requirement_key UNIQUE (project_id, key),
    CONSTRAINT chk_req_priority CHECK (priority IN ('critical', 'high', 'medium', 'low')),
    CONSTRAINT chk_req_status CHECK (status IN ('draft', 'approved', 'implemented', 'verified', 'deprecated'))
);

CREATE INDEX idx_requirements_project ON requirements(project_id) WHERE deleted_at IS NULL;
CREATE INDEX idx_requirements_parent ON requirements(parent_id) WHERE deleted_at IS NULL;
CREATE INDEX idx_requirements_external ON requirements(external_source, external_id) WHERE deleted_at IS NULL;
```

### 5.2 Requirement Test Case Links

Traceability between requirements and test cases (FR-RM-003).

```sql
CREATE TABLE requirement_test_cases (
    id                  UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    requirement_id      UUID NOT NULL REFERENCES requirements(id),
    test_case_id        UUID NOT NULL REFERENCES test_cases(id),

    -- Link metadata
    coverage_type       VARCHAR(50) DEFAULT 'full',
    created_by          UUID NOT NULL REFERENCES users(id),

    -- Timestamps
    created_at          TIMESTAMP WITH TIME ZONE DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT uq_req_tc UNIQUE (requirement_id, test_case_id),
    CONSTRAINT chk_coverage_type CHECK (coverage_type IN ('full', 'partial', 'indirect'))
);

CREATE INDEX idx_req_tc_requirement ON requirement_test_cases(requirement_id);
CREATE INDEX idx_req_tc_test_case ON requirement_test_cases(test_case_id);
```

---

## 6. Defect Management Entities

### 6.1 Workflow Definitions

Customizable defect workflows (FR-DM-002).

```sql
CREATE TABLE workflows (
    id                  UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    project_id          UUID NOT NULL REFERENCES projects(id),

    -- Identity
    name                VARCHAR(255) NOT NULL,
    description         TEXT,

    -- Type
    entity_type         VARCHAR(50) NOT NULL DEFAULT 'defect',
    is_default          BOOLEAN DEFAULT FALSE,

    -- Timestamps
    created_at          TIMESTAMP WITH TIME ZONE DEFAULT CURRENT_TIMESTAMP,
    updated_at          TIMESTAMP WITH TIME ZONE DEFAULT CURRENT_TIMESTAMP,
    deleted_at          TIMESTAMP WITH TIME ZONE,

    CONSTRAINT chk_workflow_entity CHECK (entity_type IN ('defect', 'test_case', 'requirement'))
);

CREATE TABLE workflow_statuses (
    id                  UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    workflow_id         UUID NOT NULL REFERENCES workflows(id),

    -- Status definition
    name                VARCHAR(100) NOT NULL,
    description         TEXT,
    color               VARCHAR(7),

    -- Status type
    status_type         VARCHAR(50) DEFAULT 'in_progress',
    is_initial          BOOLEAN DEFAULT FALSE,
    is_final            BOOLEAN DEFAULT FALSE,

    -- Ordering
    sort_order          INTEGER DEFAULT 0,

    -- Timestamps
    created_at          TIMESTAMP WITH TIME ZONE DEFAULT CURRENT_TIMESTAMP,
    updated_at          TIMESTAMP WITH TIME ZONE DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT chk_status_type CHECK (status_type IN ('open', 'in_progress', 'resolved', 'closed'))
);

CREATE TABLE workflow_transitions (
    id                  UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    workflow_id         UUID NOT NULL REFERENCES workflows(id),

    -- Transition definition
    name                VARCHAR(100) NOT NULL,
    from_status_id      UUID NOT NULL REFERENCES workflow_statuses(id),
    to_status_id        UUID NOT NULL REFERENCES workflow_statuses(id),

    -- Permissions (roles that can perform this transition)
    allowed_roles       JSONB DEFAULT '[]',

    -- Timestamps
    created_at          TIMESTAMP WITH TIME ZONE DEFAULT CURRENT_TIMESTAMP,
    updated_at          TIMESTAMP WITH TIME ZONE DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT uq_transition UNIQUE (workflow_id, from_status_id, to_status_id)
);

CREATE INDEX idx_workflow_statuses_workflow ON workflow_statuses(workflow_id);
CREATE INDEX idx_workflow_transitions_workflow ON workflow_transitions(workflow_id);
```

### 6.2 Defects

Core defect/incident entity (FR-DM-001 through FR-DM-008).

```sql
CREATE TABLE defects (
    id                  UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    project_id          UUID NOT NULL REFERENCES projects(id),

    -- Identity
    key                 VARCHAR(50) NOT NULL,
    summary             VARCHAR(500) NOT NULL,
    description         TEXT,

    -- Reproduction
    steps_to_reproduce  TEXT,
    expected_result     TEXT,
    actual_result       TEXT,
    environment         TEXT,

    -- Classification (FR-DM-007)
    defect_type         VARCHAR(50) DEFAULT 'bug',
    category            VARCHAR(100),
    severity            VARCHAR(20) NOT NULL DEFAULT 'medium',
    priority            VARCHAR(20) NOT NULL DEFAULT 'medium',

    -- Status (from workflow)
    workflow_id         UUID REFERENCES workflows(id),
    status_id           UUID REFERENCES workflow_statuses(id),
    resolution          VARCHAR(100),

    -- Assignment (FR-DM-003)
    reported_by         UUID NOT NULL REFERENCES users(id),
    assigned_to         UUID REFERENCES users(id),

    -- Dates
    due_date            DATE,
    resolved_at         TIMESTAMP WITH TIME ZONE,
    verified_at         TIMESTAMP WITH TIME ZONE,

    -- SLA tracking (FR-DM-008)
    sla_due_date        TIMESTAMP WITH TIME ZONE,
    sla_breached        BOOLEAN DEFAULT FALSE,

    -- External reference
    external_id         VARCHAR(255),
    external_url        VARCHAR(500),

    -- Metrics
    reopen_count        INTEGER DEFAULT 0,

    -- Timestamps
    created_at          TIMESTAMP WITH TIME ZONE DEFAULT CURRENT_TIMESTAMP,
    updated_at          TIMESTAMP WITH TIME ZONE DEFAULT CURRENT_TIMESTAMP,
    deleted_at          TIMESTAMP WITH TIME ZONE,

    CONSTRAINT uq_defect_key UNIQUE (project_id, key),
    CONSTRAINT chk_defect_severity CHECK (severity IN ('critical', 'high', 'medium', 'low')),
    CONSTRAINT chk_defect_priority CHECK (priority IN ('critical', 'high', 'medium', 'low'))
);

CREATE INDEX idx_defects_project ON defects(project_id) WHERE deleted_at IS NULL;
CREATE INDEX idx_defects_status ON defects(project_id, status_id) WHERE deleted_at IS NULL;
CREATE INDEX idx_defects_assigned ON defects(assigned_to) WHERE deleted_at IS NULL;
CREATE INDEX idx_defects_reporter ON defects(reported_by) WHERE deleted_at IS NULL;
CREATE INDEX idx_defects_sla ON defects(sla_due_date) WHERE deleted_at IS NULL AND sla_breached = FALSE;
```

### 6.3 Defect Links

Links between defects, test cases, requirements, and other defects (FR-DM-004).

```sql
CREATE TABLE defect_links (
    id                  UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    defect_id           UUID NOT NULL REFERENCES defects(id),

    -- Link target (polymorphic)
    linked_entity_type  VARCHAR(50) NOT NULL,
    linked_entity_id    UUID NOT NULL,

    -- Link type
    link_type           VARCHAR(50) NOT NULL DEFAULT 'related',

    -- Metadata
    created_by          UUID NOT NULL REFERENCES users(id),

    -- Timestamps
    created_at          TIMESTAMP WITH TIME ZONE DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT chk_link_entity_type CHECK (linked_entity_type IN ('defect', 'test_case', 'requirement', 'execution_result', 'step_result')),
    CONSTRAINT chk_link_type CHECK (link_type IN ('related', 'duplicate', 'blocks', 'blocked_by', 'causes', 'caused_by', 'parent', 'child'))
);

CREATE INDEX idx_defect_links_defect ON defect_links(defect_id);
CREATE INDEX idx_defect_links_entity ON defect_links(linked_entity_type, linked_entity_id);
```

### 6.4 Assignment History

Track assignment changes for defects (FR-DM-003).

```sql
CREATE TABLE assignment_history (
    id                  UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    defect_id           UUID NOT NULL REFERENCES defects(id),

    -- Assignment details
    assigned_from       UUID REFERENCES users(id),
    assigned_to         UUID REFERENCES users(id),
    assigned_by         UUID NOT NULL REFERENCES users(id),

    -- Reason
    reason              TEXT,

    -- Timestamps
    created_at          TIMESTAMP WITH TIME ZONE DEFAULT CURRENT_TIMESTAMP
);

CREATE INDEX idx_assignment_history_defect ON assignment_history(defect_id);
```

---

## 7. Supporting Entities

### 7.1 Attachments

File attachments for test cases, defects, and execution results (FR-TC-007, FR-DM-005, FR-TE-003).

```sql
CREATE TABLE attachments (
    id                  UUID PRIMARY KEY DEFAULT gen_random_uuid(),

    -- Polymorphic owner
    entity_type         VARCHAR(50) NOT NULL,
    entity_id           UUID NOT NULL,

    -- File details
    file_name           VARCHAR(255) NOT NULL,
    file_size           BIGINT NOT NULL,
    mime_type           VARCHAR(100),

    -- Storage
    storage_provider    VARCHAR(50) DEFAULT 'local',
    storage_path        VARCHAR(500) NOT NULL,
    storage_url         VARCHAR(500),

    -- Metadata
    description         TEXT,
    uploaded_by         UUID NOT NULL REFERENCES users(id),

    -- Timestamps
    created_at          TIMESTAMP WITH TIME ZONE DEFAULT CURRENT_TIMESTAMP,
    deleted_at          TIMESTAMP WITH TIME ZONE,

    CONSTRAINT chk_attachment_entity CHECK (entity_type IN ('test_case', 'defect', 'execution_result', 'step_result', 'requirement', 'comment'))
);

CREATE INDEX idx_attachments_entity ON attachments(entity_type, entity_id) WHERE deleted_at IS NULL;
```

### 7.2 Comments

Comments on various entities (BR-006).

```sql
CREATE TABLE comments (
    id                  UUID PRIMARY KEY DEFAULT gen_random_uuid(),

    -- Polymorphic owner
    entity_type         VARCHAR(50) NOT NULL,
    entity_id           UUID NOT NULL,

    -- Threading
    parent_comment_id   UUID REFERENCES comments(id),

    -- Content
    content             TEXT NOT NULL,

    -- Mentions (array of user IDs)
    mentions            JSONB DEFAULT '[]',

    -- Authorship
    created_by          UUID NOT NULL REFERENCES users(id),

    -- Edit tracking
    is_edited           BOOLEAN DEFAULT FALSE,
    edited_at           TIMESTAMP WITH TIME ZONE,

    -- Timestamps
    created_at          TIMESTAMP WITH TIME ZONE DEFAULT CURRENT_TIMESTAMP,
    updated_at          TIMESTAMP WITH TIME ZONE DEFAULT CURRENT_TIMESTAMP,
    deleted_at          TIMESTAMP WITH TIME ZONE,

    CONSTRAINT chk_comment_entity CHECK (entity_type IN ('test_case', 'test_plan', 'test_run', 'defect', 'requirement', 'execution_result'))
);

CREATE INDEX idx_comments_entity ON comments(entity_type, entity_id) WHERE deleted_at IS NULL;
CREATE INDEX idx_comments_author ON comments(created_by) WHERE deleted_at IS NULL;
```

### 7.3 Tags

Tagging system for organization (FR-TC-002).

```sql
CREATE TABLE tags (
    id                  UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    project_id          UUID NOT NULL REFERENCES projects(id),

    -- Tag details
    name                VARCHAR(100) NOT NULL,
    color               VARCHAR(7),
    description         TEXT,

    -- Timestamps
    created_at          TIMESTAMP WITH TIME ZONE DEFAULT CURRENT_TIMESTAMP,
    updated_at          TIMESTAMP WITH TIME ZONE DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT uq_tag_project_name UNIQUE (project_id, name)
);

CREATE TABLE entity_tags (
    id                  UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    tag_id              UUID NOT NULL REFERENCES tags(id),

    -- Polymorphic entity
    entity_type         VARCHAR(50) NOT NULL,
    entity_id           UUID NOT NULL,

    -- Timestamps
    created_at          TIMESTAMP WITH TIME ZONE DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT uq_entity_tag UNIQUE (tag_id, entity_type, entity_id),
    CONSTRAINT chk_tag_entity CHECK (entity_type IN ('test_case', 'defect', 'requirement', 'test_plan'))
);

CREATE INDEX idx_entity_tags_entity ON entity_tags(entity_type, entity_id);
CREATE INDEX idx_entity_tags_tag ON entity_tags(tag_id);
```

### 7.4 Custom Fields

Project-configurable custom fields (FR-TC-008, FR-DM-007).

```sql
CREATE TABLE custom_field_definitions (
    id                  UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    project_id          UUID NOT NULL REFERENCES projects(id),

    -- Field definition
    name                VARCHAR(100) NOT NULL,
    label               VARCHAR(255) NOT NULL,
    description         TEXT,

    -- Field type
    field_type          VARCHAR(50) NOT NULL,

    -- Applicable entity types
    entity_types        JSONB NOT NULL DEFAULT '[]',

    -- Configuration
    is_required         BOOLEAN DEFAULT FALSE,
    default_value       TEXT,

    -- Options for select/multiselect
    options             JSONB DEFAULT '[]',

    -- Validation
    validation_rules    JSONB DEFAULT '{}',

    -- Display
    sort_order          INTEGER DEFAULT 0,
    is_visible          BOOLEAN DEFAULT TRUE,

    -- Timestamps
    created_at          TIMESTAMP WITH TIME ZONE DEFAULT CURRENT_TIMESTAMP,
    updated_at          TIMESTAMP WITH TIME ZONE DEFAULT CURRENT_TIMESTAMP,
    deleted_at          TIMESTAMP WITH TIME ZONE,

    CONSTRAINT uq_custom_field_name UNIQUE (project_id, name),
    CONSTRAINT chk_field_type CHECK (field_type IN ('text', 'textarea', 'number', 'date', 'datetime', 'select', 'multiselect', 'checkbox', 'user', 'url'))
);

CREATE TABLE custom_field_values (
    id                  UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    custom_field_id     UUID NOT NULL REFERENCES custom_field_definitions(id),

    -- Polymorphic entity
    entity_type         VARCHAR(50) NOT NULL,
    entity_id           UUID NOT NULL,

    -- Value (stored as text, parsed based on field type)
    value               TEXT,

    -- For multiselect and user fields (array values)
    array_value         JSONB,

    -- Timestamps
    created_at          TIMESTAMP WITH TIME ZONE DEFAULT CURRENT_TIMESTAMP,
    updated_at          TIMESTAMP WITH TIME ZONE DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT uq_custom_field_value UNIQUE (custom_field_id, entity_type, entity_id)
);

CREATE INDEX idx_custom_field_defs_project ON custom_field_definitions(project_id) WHERE deleted_at IS NULL;
CREATE INDEX idx_custom_field_values_entity ON custom_field_values(entity_type, entity_id);
CREATE INDEX idx_custom_field_values_field ON custom_field_values(custom_field_id);
```

---

## 8. Audit and Security Entities

### 8.1 Audit Logs

Comprehensive audit trail for compliance (Section 9.3).

```sql
CREATE TABLE audit_logs (
    id                  UUID PRIMARY KEY DEFAULT gen_random_uuid(),

    -- Actor
    user_id             UUID REFERENCES users(id),
    user_email          VARCHAR(255),
    ip_address          INET,
    user_agent          TEXT,

    -- Organization/Project context
    organization_id     UUID REFERENCES organizations(id),
    project_id          UUID REFERENCES projects(id),

    -- Action details
    action              VARCHAR(100) NOT NULL,
    entity_type         VARCHAR(50),
    entity_id           UUID,
    entity_key          VARCHAR(100),

    -- Change details
    old_values          JSONB,
    new_values          JSONB,

    -- Additional context
    metadata            JSONB DEFAULT '{}',

    -- Integrity
    checksum            VARCHAR(64),

    -- Timestamp (never updated)
    created_at          TIMESTAMP WITH TIME ZONE DEFAULT CURRENT_TIMESTAMP
);

-- Partitioned by month for performance
CREATE INDEX idx_audit_logs_org ON audit_logs(organization_id, created_at);
CREATE INDEX idx_audit_logs_user ON audit_logs(user_id, created_at);
CREATE INDEX idx_audit_logs_entity ON audit_logs(entity_type, entity_id);
CREATE INDEX idx_audit_logs_action ON audit_logs(action, created_at);
```

### 8.2 Sessions

User session management.

```sql
CREATE TABLE user_sessions (
    id                  UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    user_id             UUID NOT NULL REFERENCES users(id),

    -- Session details
    token_hash          VARCHAR(255) NOT NULL,

    -- Device info
    ip_address          INET,
    user_agent          TEXT,
    device_type         VARCHAR(50),

    -- Validity
    expires_at          TIMESTAMP WITH TIME ZONE NOT NULL,
    revoked_at          TIMESTAMP WITH TIME ZONE,

    -- Timestamps
    created_at          TIMESTAMP WITH TIME ZONE DEFAULT CURRENT_TIMESTAMP,
    last_active_at      TIMESTAMP WITH TIME ZONE DEFAULT CURRENT_TIMESTAMP
);

CREATE INDEX idx_sessions_user ON user_sessions(user_id) WHERE revoked_at IS NULL;
CREATE INDEX idx_sessions_token ON user_sessions(token_hash);
```

### 8.3 Notifications

In-app notification system (BR-006).

```sql
CREATE TABLE notifications (
    id                  UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    user_id             UUID NOT NULL REFERENCES users(id),

    -- Notification content
    title               VARCHAR(255) NOT NULL,
    message             TEXT,
    notification_type   VARCHAR(50) NOT NULL,

    -- Link to entity
    entity_type         VARCHAR(50),
    entity_id           UUID,

    -- Status
    is_read             BOOLEAN DEFAULT FALSE,
    read_at             TIMESTAMP WITH TIME ZONE,

    -- Timestamps
    created_at          TIMESTAMP WITH TIME ZONE DEFAULT CURRENT_TIMESTAMP
);

CREATE INDEX idx_notifications_user ON notifications(user_id, is_read, created_at);
```

---

## 9. Integration Entities

### 9.1 External Integrations

Configuration for external tool integrations (Section 7).

```sql
CREATE TABLE integrations (
    id                  UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    project_id          UUID NOT NULL REFERENCES projects(id),

    -- Integration details
    name                VARCHAR(100) NOT NULL,
    integration_type    VARCHAR(50) NOT NULL,
    provider            VARCHAR(50) NOT NULL,

    -- Configuration (encrypted)
    config              JSONB NOT NULL DEFAULT '{}',

    -- Status
    status              VARCHAR(20) DEFAULT 'active',
    last_sync_at        TIMESTAMP WITH TIME ZONE,
    last_error          TEXT,

    -- Timestamps
    created_at          TIMESTAMP WITH TIME ZONE DEFAULT CURRENT_TIMESTAMP,
    updated_at          TIMESTAMP WITH TIME ZONE DEFAULT CURRENT_TIMESTAMP,
    deleted_at          TIMESTAMP WITH TIME ZONE,

    CONSTRAINT chk_integration_type CHECK (integration_type IN ('issue_tracker', 'ci_cd', 'automation', 'vcs', 'communication', 'identity', 'requirements'))
);

CREATE INDEX idx_integrations_project ON integrations(project_id) WHERE deleted_at IS NULL;
```

### 9.2 Webhooks

Outbound webhook configuration (FR-AI-006).

```sql
CREATE TABLE webhooks (
    id                  UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    project_id          UUID NOT NULL REFERENCES projects(id),

    -- Webhook details
    name                VARCHAR(100) NOT NULL,
    url                 VARCHAR(500) NOT NULL,
    secret              VARCHAR(255),

    -- Events to trigger
    events              JSONB NOT NULL DEFAULT '[]',

    -- Configuration
    is_active           BOOLEAN DEFAULT TRUE,
    retry_count         INTEGER DEFAULT 3,

    -- Status
    last_triggered_at   TIMESTAMP WITH TIME ZONE,
    last_status         INTEGER,
    failure_count       INTEGER DEFAULT 0,

    -- Timestamps
    created_at          TIMESTAMP WITH TIME ZONE DEFAULT CURRENT_TIMESTAMP,
    updated_at          TIMESTAMP WITH TIME ZONE DEFAULT CURRENT_TIMESTAMP,
    deleted_at          TIMESTAMP WITH TIME ZONE
);

CREATE TABLE webhook_deliveries (
    id                  UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    webhook_id          UUID NOT NULL REFERENCES webhooks(id),

    -- Delivery details
    event_type          VARCHAR(100) NOT NULL,
    payload             JSONB NOT NULL,

    -- Response
    response_status     INTEGER,
    response_body       TEXT,
    duration_ms         INTEGER,

    -- Retry tracking
    attempt_number      INTEGER DEFAULT 1,

    -- Timestamps
    created_at          TIMESTAMP WITH TIME ZONE DEFAULT CURRENT_TIMESTAMP
);

CREATE INDEX idx_webhooks_project ON webhooks(project_id) WHERE deleted_at IS NULL;
CREATE INDEX idx_webhook_deliveries_webhook ON webhook_deliveries(webhook_id, created_at);
```

### 9.3 API Keys

API access management.

```sql
CREATE TABLE api_keys (
    id                  UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    organization_id     UUID NOT NULL REFERENCES organizations(id),
    project_id          UUID REFERENCES projects(id),

    -- Key details
    name                VARCHAR(100) NOT NULL,
    key_hash            VARCHAR(255) NOT NULL,
    key_prefix          VARCHAR(10) NOT NULL,

    -- Permissions
    scopes              JSONB NOT NULL DEFAULT '[]',

    -- Validity
    expires_at          TIMESTAMP WITH TIME ZONE,
    revoked_at          TIMESTAMP WITH TIME ZONE,

    -- Usage tracking
    last_used_at        TIMESTAMP WITH TIME ZONE,
    usage_count         BIGINT DEFAULT 0,

    -- Ownership
    created_by          UUID NOT NULL REFERENCES users(id),

    -- Timestamps
    created_at          TIMESTAMP WITH TIME ZONE DEFAULT CURRENT_TIMESTAMP,
    updated_at          TIMESTAMP WITH TIME ZONE DEFAULT CURRENT_TIMESTAMP
);

CREATE INDEX idx_api_keys_org ON api_keys(organization_id) WHERE revoked_at IS NULL;
CREATE INDEX idx_api_keys_prefix ON api_keys(key_prefix);
```

---

## 10. Indexes and Performance Considerations

### 10.1 Full-Text Search Indexes

For PostgreSQL full-text search (before Elasticsearch integration):

```sql
-- Test cases full-text search
ALTER TABLE test_cases ADD COLUMN search_vector tsvector;

CREATE INDEX idx_test_cases_search ON test_cases USING GIN(search_vector);

CREATE FUNCTION test_cases_search_trigger() RETURNS trigger AS $$
BEGIN
    NEW.search_vector :=
        setweight(to_tsvector('english', COALESCE(NEW.title, '')), 'A') ||
        setweight(to_tsvector('english', COALESCE(NEW.description, '')), 'B') ||
        setweight(to_tsvector('english', COALESCE(NEW.preconditions, '')), 'C');
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

CREATE TRIGGER test_cases_search_update
    BEFORE INSERT OR UPDATE ON test_cases
    FOR EACH ROW EXECUTE FUNCTION test_cases_search_trigger();

-- Defects full-text search
ALTER TABLE defects ADD COLUMN search_vector tsvector;

CREATE INDEX idx_defects_search ON defects USING GIN(search_vector);

CREATE FUNCTION defects_search_trigger() RETURNS trigger AS $$
BEGIN
    NEW.search_vector :=
        setweight(to_tsvector('english', COALESCE(NEW.summary, '')), 'A') ||
        setweight(to_tsvector('english', COALESCE(NEW.description, '')), 'B') ||
        setweight(to_tsvector('english', COALESCE(NEW.steps_to_reproduce, '')), 'C');
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

CREATE TRIGGER defects_search_update
    BEFORE INSERT OR UPDATE ON defects
    FOR EACH ROW EXECUTE FUNCTION defects_search_trigger();
```

### 10.2 Composite Indexes for Common Queries

```sql
-- Test execution progress
CREATE INDEX idx_exec_results_run_status ON execution_results(test_run_id, status);

-- Defect dashboard
CREATE INDEX idx_defects_dashboard ON defects(project_id, status_id, priority, severity)
    WHERE deleted_at IS NULL;

-- Requirements coverage
CREATE INDEX idx_req_tc_coverage ON requirement_test_cases(requirement_id);

-- User workload
CREATE INDEX idx_user_assignments ON test_suite_cases(assigned_to, due_date)
    WHERE status != 'completed';

-- SLA monitoring
CREATE INDEX idx_defects_sla_monitoring ON defects(project_id, sla_due_date, sla_breached)
    WHERE deleted_at IS NULL AND sla_breached = FALSE;
```

### 10.3 Partitioning Strategy

For large tables that grow over time:

```sql
-- Audit logs partitioned by month
CREATE TABLE audit_logs (
    id UUID NOT NULL,
    created_at TIMESTAMP WITH TIME ZONE NOT NULL,
    -- ... other columns
) PARTITION BY RANGE (created_at);

-- Create partitions
CREATE TABLE audit_logs_2025_01 PARTITION OF audit_logs
    FOR VALUES FROM ('2025-01-01') TO ('2025-02-01');
CREATE TABLE audit_logs_2025_02 PARTITION OF audit_logs
    FOR VALUES FROM ('2025-02-01') TO ('2025-03-01');
-- Continue for future months...

-- Execution results partitioned by project (for large deployments)
-- Consider partitioning by project_id for very large installations
```

### 10.4 Performance Recommendations

1. **Connection Pooling**: Use PgBouncer or similar for connection management
2. **Read Replicas**: Configure read replicas for reporting queries
3. **Caching Strategy**:
   - Cache user sessions in Redis
   - Cache project configurations
   - Cache workflow definitions
4. **Batch Operations**: Use bulk insert/update operations for imports
5. **Async Processing**: Queue report generation and exports

---

## Appendix A: Entity Summary

| Entity | Description | Key Relationships |
|--------|-------------|-------------------|
| Organization | Tenant container | Has many Projects, Users |
| User | System user account | Belongs to Organizations, Projects |
| Project | Primary work container | Has Test Cases, Plans, Defects |
| Role | Permission grouping | Assigned to Users per Project |
| Folder | Hierarchical organization | Contains Test Cases, Requirements |
| Test Case | Test definition (versioned) | Has Steps, Links to Requirements |
| Shared Step | Reusable step group | Referenced by Test Cases |
| Test Plan | Test cycle definition | Contains Test Suites |
| Test Suite | Test case grouping | Contains Test Suite Cases |
| Test Run | Execution instance | Has Execution Results |
| Execution Result | Test case execution | Has Step Results |
| Requirement | Product requirement | Links to Test Cases, Defects |
| Defect | Bug/incident record | Links to Test Cases, Requirements |
| Workflow | Status transition rules | Applied to Defects |
| Attachment | File upload | Polymorphic attachment |
| Comment | Discussion thread | Polymorphic comment |
| Tag | Label for categorization | Applied to multiple entities |
| Custom Field | Project-specific field | Values stored per entity |
| Audit Log | Change history | Records all modifications |
| Integration | External tool config | Per-project configuration |
| Webhook | Outbound notification | Event-triggered delivery |

---

## Appendix B: Revision History

| Version | Date | Author | Changes |
|---------|------|--------|---------|
| 1.0 | Dec 2025 | Data Architecture Team | Initial data model |
