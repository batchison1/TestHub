-- ============================================================================
-- TestHub Pro Database Schema
-- Version: 1.0
-- Database: PostgreSQL 15+
-- ============================================================================

-- Enable required extensions
CREATE EXTENSION IF NOT EXISTS "uuid-ossp";
CREATE EXTENSION IF NOT EXISTS "pgcrypto";

-- ============================================================================
-- SECTION 1: CORE DOMAIN ENTITIES
-- ============================================================================

-- ----------------------------------------------------------------------------
-- 1.1 Organizations (Multi-tenant container)
-- ----------------------------------------------------------------------------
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

-- ----------------------------------------------------------------------------
-- 1.2 Users
-- ----------------------------------------------------------------------------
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

-- ----------------------------------------------------------------------------
-- 1.3 Roles
-- ----------------------------------------------------------------------------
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

-- ----------------------------------------------------------------------------
-- 1.4 Projects
-- ----------------------------------------------------------------------------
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

-- ----------------------------------------------------------------------------
-- 1.5 Organization Users
-- ----------------------------------------------------------------------------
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

CREATE INDEX idx_org_users_org ON organization_users(organization_id);
CREATE INDEX idx_org_users_user ON organization_users(user_id);

-- ----------------------------------------------------------------------------
-- 1.6 Project Users
-- ----------------------------------------------------------------------------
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

-- ----------------------------------------------------------------------------
-- 1.7 Folders (Hierarchical organization)
-- ----------------------------------------------------------------------------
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

-- ============================================================================
-- SECTION 2: TEST MANAGEMENT ENTITIES
-- ============================================================================

-- ----------------------------------------------------------------------------
-- 2.1 Test Cases (with versioning)
-- ----------------------------------------------------------------------------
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

    -- Full-text search
    search_vector       tsvector,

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
CREATE INDEX idx_test_cases_search ON test_cases USING GIN(search_vector);

-- Trigger for full-text search
CREATE OR REPLACE FUNCTION test_cases_search_trigger() RETURNS trigger AS $$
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

-- ----------------------------------------------------------------------------
-- 2.2 Shared Steps (Reusable step groups)
-- ----------------------------------------------------------------------------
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

-- ----------------------------------------------------------------------------
-- 2.3 Test Case Steps
-- ----------------------------------------------------------------------------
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
        (test_case_id IS NULL AND shared_step_id IS NOT NULL) OR
        (test_case_id IS NOT NULL AND referenced_shared_step_id IS NOT NULL)
    )
);

CREATE INDEX idx_tc_steps_test_case ON test_case_steps(test_case_id);
CREATE INDEX idx_tc_steps_shared ON test_case_steps(shared_step_id);
CREATE INDEX idx_tc_steps_referenced ON test_case_steps(referenced_shared_step_id);

-- ----------------------------------------------------------------------------
-- 2.4 Test Data Sets (Data-driven testing)
-- ----------------------------------------------------------------------------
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

CREATE INDEX idx_test_data_sets_project ON test_data_sets(project_id) WHERE deleted_at IS NULL;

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

CREATE INDEX idx_test_data_rows_set ON test_data_rows(test_data_set_id);

-- Link test cases to data sets
CREATE TABLE test_case_data_sets (
    id                  UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    test_case_id        UUID NOT NULL REFERENCES test_cases(id),
    test_data_set_id    UUID NOT NULL REFERENCES test_data_sets(id),

    created_at          TIMESTAMP WITH TIME ZONE DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT uq_tc_data_set UNIQUE (test_case_id, test_data_set_id)
);

CREATE INDEX idx_tc_data_sets_case ON test_case_data_sets(test_case_id);
CREATE INDEX idx_tc_data_sets_set ON test_case_data_sets(test_data_set_id);

-- ----------------------------------------------------------------------------
-- 2.5 Test Plans
-- ----------------------------------------------------------------------------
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

    -- Entry/Exit Criteria
    entry_criteria      TEXT,
    exit_criteria       TEXT,

    -- Status
    status              VARCHAR(50) DEFAULT 'draft',

    -- Ownership
    created_by          UUID NOT NULL REFERENCES users(id),
    owner_id            UUID REFERENCES users(id),

    -- Template support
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

-- ----------------------------------------------------------------------------
-- 2.6 Test Suites
-- ----------------------------------------------------------------------------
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
CREATE INDEX idx_test_suites_parent ON test_suites(parent_suite_id) WHERE deleted_at IS NULL;

-- ----------------------------------------------------------------------------
-- 2.7 Test Suite Cases (Junction table)
-- ----------------------------------------------------------------------------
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

-- ----------------------------------------------------------------------------
-- 2.8 Test Runs
-- ----------------------------------------------------------------------------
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

-- ----------------------------------------------------------------------------
-- 2.9 Execution Results
-- ----------------------------------------------------------------------------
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

    -- For re-execution tracking
    execution_number    INTEGER DEFAULT 1,

    -- Automation details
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

-- ----------------------------------------------------------------------------
-- 2.10 Step Results
-- ----------------------------------------------------------------------------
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
CREATE INDEX idx_step_results_step ON step_results(test_case_step_id);

-- ============================================================================
-- SECTION 3: REQUIREMENTS MANAGEMENT ENTITIES
-- ============================================================================

-- ----------------------------------------------------------------------------
-- 3.1 Requirements
-- ----------------------------------------------------------------------------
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
CREATE INDEX idx_requirements_folder ON requirements(folder_id) WHERE deleted_at IS NULL;
CREATE INDEX idx_requirements_external ON requirements(external_source, external_id) WHERE deleted_at IS NULL;

-- ----------------------------------------------------------------------------
-- 3.2 Requirement Test Case Links (Traceability)
-- ----------------------------------------------------------------------------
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

-- ============================================================================
-- SECTION 4: DEFECT MANAGEMENT ENTITIES
-- ============================================================================

-- ----------------------------------------------------------------------------
-- 4.1 Workflows
-- ----------------------------------------------------------------------------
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

CREATE INDEX idx_workflows_project ON workflows(project_id) WHERE deleted_at IS NULL;

-- ----------------------------------------------------------------------------
-- 4.2 Workflow Statuses
-- ----------------------------------------------------------------------------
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

CREATE INDEX idx_workflow_statuses_workflow ON workflow_statuses(workflow_id);

-- ----------------------------------------------------------------------------
-- 4.3 Workflow Transitions
-- ----------------------------------------------------------------------------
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

CREATE INDEX idx_workflow_transitions_workflow ON workflow_transitions(workflow_id);
CREATE INDEX idx_workflow_transitions_from ON workflow_transitions(from_status_id);
CREATE INDEX idx_workflow_transitions_to ON workflow_transitions(to_status_id);

-- ----------------------------------------------------------------------------
-- 4.4 Defects
-- ----------------------------------------------------------------------------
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

    -- Classification
    defect_type         VARCHAR(50) DEFAULT 'bug',
    category            VARCHAR(100),
    severity            VARCHAR(20) NOT NULL DEFAULT 'medium',
    priority            VARCHAR(20) NOT NULL DEFAULT 'medium',

    -- Status (from workflow)
    workflow_id         UUID REFERENCES workflows(id),
    status_id           UUID REFERENCES workflow_statuses(id),
    resolution          VARCHAR(100),

    -- Assignment
    reported_by         UUID NOT NULL REFERENCES users(id),
    assigned_to         UUID REFERENCES users(id),

    -- Dates
    due_date            DATE,
    resolved_at         TIMESTAMP WITH TIME ZONE,
    verified_at         TIMESTAMP WITH TIME ZONE,

    -- SLA tracking
    sla_due_date        TIMESTAMP WITH TIME ZONE,
    sla_breached        BOOLEAN DEFAULT FALSE,

    -- External reference
    external_id         VARCHAR(255),
    external_url        VARCHAR(500),

    -- Metrics
    reopen_count        INTEGER DEFAULT 0,

    -- Full-text search
    search_vector       tsvector,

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
CREATE INDEX idx_defects_search ON defects USING GIN(search_vector);

-- Trigger for full-text search
CREATE OR REPLACE FUNCTION defects_search_trigger() RETURNS trigger AS $$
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

-- ----------------------------------------------------------------------------
-- 4.5 Defect Links
-- ----------------------------------------------------------------------------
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

-- ----------------------------------------------------------------------------
-- 4.6 Assignment History
-- ----------------------------------------------------------------------------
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

-- ============================================================================
-- SECTION 5: SUPPORTING ENTITIES
-- ============================================================================

-- ----------------------------------------------------------------------------
-- 5.1 Attachments
-- ----------------------------------------------------------------------------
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
CREATE INDEX idx_attachments_uploader ON attachments(uploaded_by) WHERE deleted_at IS NULL;

-- ----------------------------------------------------------------------------
-- 5.2 Comments
-- ----------------------------------------------------------------------------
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
CREATE INDEX idx_comments_parent ON comments(parent_comment_id) WHERE deleted_at IS NULL;

-- ----------------------------------------------------------------------------
-- 5.3 Tags
-- ----------------------------------------------------------------------------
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

CREATE INDEX idx_tags_project ON tags(project_id);

-- ----------------------------------------------------------------------------
-- 5.4 Entity Tags (Junction table)
-- ----------------------------------------------------------------------------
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

-- ----------------------------------------------------------------------------
-- 5.5 Custom Field Definitions
-- ----------------------------------------------------------------------------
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

CREATE INDEX idx_custom_field_defs_project ON custom_field_definitions(project_id) WHERE deleted_at IS NULL;

-- ----------------------------------------------------------------------------
-- 5.6 Custom Field Values
-- ----------------------------------------------------------------------------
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

CREATE INDEX idx_custom_field_values_entity ON custom_field_values(entity_type, entity_id);
CREATE INDEX idx_custom_field_values_field ON custom_field_values(custom_field_id);

-- ============================================================================
-- SECTION 6: AUDIT AND SECURITY ENTITIES
-- ============================================================================

-- ----------------------------------------------------------------------------
-- 6.1 Audit Logs
-- ----------------------------------------------------------------------------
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

CREATE INDEX idx_audit_logs_org ON audit_logs(organization_id, created_at);
CREATE INDEX idx_audit_logs_project ON audit_logs(project_id, created_at);
CREATE INDEX idx_audit_logs_user ON audit_logs(user_id, created_at);
CREATE INDEX idx_audit_logs_entity ON audit_logs(entity_type, entity_id);
CREATE INDEX idx_audit_logs_action ON audit_logs(action, created_at);

-- ----------------------------------------------------------------------------
-- 6.2 User Sessions
-- ----------------------------------------------------------------------------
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
CREATE INDEX idx_sessions_expires ON user_sessions(expires_at) WHERE revoked_at IS NULL;

-- ----------------------------------------------------------------------------
-- 6.3 Notifications
-- ----------------------------------------------------------------------------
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
CREATE INDEX idx_notifications_unread ON notifications(user_id) WHERE is_read = FALSE;

-- ============================================================================
-- SECTION 7: INTEGRATION ENTITIES
-- ============================================================================

-- ----------------------------------------------------------------------------
-- 7.1 External Integrations
-- ----------------------------------------------------------------------------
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
CREATE INDEX idx_integrations_type ON integrations(integration_type) WHERE deleted_at IS NULL;

-- ----------------------------------------------------------------------------
-- 7.2 Webhooks
-- ----------------------------------------------------------------------------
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

CREATE INDEX idx_webhooks_project ON webhooks(project_id) WHERE deleted_at IS NULL;
CREATE INDEX idx_webhooks_active ON webhooks(project_id) WHERE deleted_at IS NULL AND is_active = TRUE;

-- ----------------------------------------------------------------------------
-- 7.3 Webhook Deliveries
-- ----------------------------------------------------------------------------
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

CREATE INDEX idx_webhook_deliveries_webhook ON webhook_deliveries(webhook_id, created_at);

-- ----------------------------------------------------------------------------
-- 7.4 API Keys
-- ----------------------------------------------------------------------------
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
CREATE INDEX idx_api_keys_project ON api_keys(project_id) WHERE revoked_at IS NULL;
CREATE INDEX idx_api_keys_prefix ON api_keys(key_prefix);

-- ============================================================================
-- SECTION 8: SEED DATA FOR DEFAULT ROLES
-- ============================================================================

-- Insert default system roles
INSERT INTO roles (id, name, description, role_type, is_system_role, permissions) VALUES
    (gen_random_uuid(), 'System Admin', 'Full system administration access', 'system', true,
     '["system:*", "organization:*", "project:*", "user:*"]'),
    (gen_random_uuid(), 'Organization Admin', 'Full organization administration access', 'organization', true,
     '["organization:read", "organization:update", "project:*", "user:manage"]'),
    (gen_random_uuid(), 'Project Admin', 'Full project administration access', 'project', true,
     '["project:*", "test_case:*", "test_plan:*", "defect:*", "requirement:*"]'),
    (gen_random_uuid(), 'Test Lead', 'Test planning and management', 'project', true,
     '["test_case:*", "test_plan:*", "test_run:*", "defect:create", "defect:update", "requirement:read"]'),
    (gen_random_uuid(), 'Tester', 'Test execution and defect logging', 'project', true,
     '["test_case:read", "test_case:create", "test_case:update", "test_run:execute", "defect:create", "defect:update"]'),
    (gen_random_uuid(), 'Developer', 'Development team access', 'project', true,
     '["test_case:read", "defect:read", "defect:update:assigned", "requirement:read"]'),
    (gen_random_uuid(), 'Viewer', 'Read-only access', 'project', true,
     '["test_case:read", "test_plan:read", "test_run:read", "defect:read", "requirement:read", "report:read"]');

-- ============================================================================
-- SECTION 9: HELPER FUNCTIONS
-- ============================================================================

-- Function to generate unique keys for entities
CREATE OR REPLACE FUNCTION generate_entity_key(
    p_project_id UUID,
    p_entity_type VARCHAR(50)
) RETURNS VARCHAR(50) AS $$
DECLARE
    v_project_key VARCHAR(20);
    v_sequence INTEGER;
    v_key VARCHAR(50);
BEGIN
    -- Get project key
    SELECT key INTO v_project_key FROM projects WHERE id = p_project_id;

    -- Get next sequence number based on entity type
    CASE p_entity_type
        WHEN 'test_case' THEN
            SELECT COALESCE(MAX(CAST(SUBSTRING(key FROM '\d+$') AS INTEGER)), 0) + 1
            INTO v_sequence FROM test_cases WHERE project_id = p_project_id;
            v_key := v_project_key || '-TC-' || v_sequence;
        WHEN 'defect' THEN
            SELECT COALESCE(MAX(CAST(SUBSTRING(key FROM '\d+$') AS INTEGER)), 0) + 1
            INTO v_sequence FROM defects WHERE project_id = p_project_id;
            v_key := v_project_key || '-DEF-' || v_sequence;
        WHEN 'requirement' THEN
            SELECT COALESCE(MAX(CAST(SUBSTRING(key FROM '\d+$') AS INTEGER)), 0) + 1
            INTO v_sequence FROM requirements WHERE project_id = p_project_id;
            v_key := v_project_key || '-REQ-' || v_sequence;
        ELSE
            RAISE EXCEPTION 'Unknown entity type: %', p_entity_type;
    END CASE;

    RETURN v_key;
END;
$$ LANGUAGE plpgsql;

-- Function to update test run statistics
CREATE OR REPLACE FUNCTION update_test_run_stats(p_test_run_id UUID) RETURNS void AS $$
BEGIN
    UPDATE test_runs SET
        total_cases = (SELECT COUNT(*) FROM execution_results WHERE test_run_id = p_test_run_id),
        passed_count = (SELECT COUNT(*) FROM execution_results WHERE test_run_id = p_test_run_id AND status = 'passed'),
        failed_count = (SELECT COUNT(*) FROM execution_results WHERE test_run_id = p_test_run_id AND status = 'failed'),
        blocked_count = (SELECT COUNT(*) FROM execution_results WHERE test_run_id = p_test_run_id AND status = 'blocked'),
        skipped_count = (SELECT COUNT(*) FROM execution_results WHERE test_run_id = p_test_run_id AND status = 'skipped'),
        updated_at = CURRENT_TIMESTAMP
    WHERE id = p_test_run_id;
END;
$$ LANGUAGE plpgsql;

-- Trigger to update test run stats on execution result changes
CREATE OR REPLACE FUNCTION trigger_update_test_run_stats() RETURNS trigger AS $$
BEGIN
    IF TG_OP = 'DELETE' THEN
        PERFORM update_test_run_stats(OLD.test_run_id);
    ELSE
        PERFORM update_test_run_stats(NEW.test_run_id);
    END IF;
    RETURN NULL;
END;
$$ LANGUAGE plpgsql;

CREATE TRIGGER execution_results_stats_trigger
    AFTER INSERT OR UPDATE OR DELETE ON execution_results
    FOR EACH ROW EXECUTE FUNCTION trigger_update_test_run_stats();

-- Function to update folder paths
CREATE OR REPLACE FUNCTION update_folder_path() RETURNS trigger AS $$
BEGIN
    IF NEW.parent_id IS NULL THEN
        NEW.path := NEW.id::TEXT;
        NEW.depth := 0;
    ELSE
        SELECT path || '/' || NEW.id::TEXT, depth + 1
        INTO NEW.path, NEW.depth
        FROM folders WHERE id = NEW.parent_id;
    END IF;
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

CREATE TRIGGER folders_path_trigger
    BEFORE INSERT OR UPDATE OF parent_id ON folders
    FOR EACH ROW EXECUTE FUNCTION update_folder_path();

-- ============================================================================
-- END OF SCHEMA
-- ============================================================================
