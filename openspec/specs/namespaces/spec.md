# namespaces Specification

## Purpose
Creates the Container Registry namespaces, private by default, with public visibility as an explicit and warned opt-in.

## Requirements

### Requirement: Namespaces map
The module SHALL create one `scaleway_registry_namespace` per entry of `namespaces` (default `{}`), keyed by the entry key, in `project_id` and `region`. Each entry has `name` (default: the key), `description` (default `""`) and `is_public` (default `false`).

#### Scenario: One namespace
- **WHEN** `namespaces = { app = { description = "app images" } }`
- **THEN** one namespace named `app`, private, with that description is planned

#### Scenario: Explicit name
- **WHEN** `namespaces = { app = { name = "team-app" } }`
- **THEN** the namespace is named `team-app` and the outputs are keyed `app`

#### Scenario: No namespace
- **WHEN** `namespaces = {}`
- **THEN** no namespace is planned

### Requirement: Name validation
A namespace name SHALL be 1 to 50 lowercase letters or digits, optionally separated by single periods, dashes or underscores (the API limit: 51 characters are rejected, verified on fr-par).

#### Scenario: Uppercase
- **WHEN** a namespace name is `Bad_Name`
- **THEN** the plan is rejected with "Namespace names must be 1-50 lowercase letters or digits, optionally separated by single periods, dashes or underscores."

#### Scenario: Too long
- **WHEN** a namespace name has 51 characters
- **THEN** the plan is rejected with the same message

### Requirement: Description validation
A namespace `description` SHALL be at most 255 characters.

#### Scenario: Long description
- **WHEN** a description has 256 characters
- **THEN** the plan is rejected with "Namespace descriptions must be at most 255 characters."

### Requirement: Private by default, public as explicit opt-in
Namespaces SHALL be private unless `is_public = true`. A public namespace SHALL also require `allow_public_namespaces = true` (default `false`), enforced by a precondition on the namespace; and the `public_namespaces` check SHALL warn whenever a namespace is public.

#### Scenario: Public refused by default
- **WHEN** `namespaces = { app = { is_public = true } }` and `allow_public_namespaces = false`
- **THEN** the plan is rejected with "Namespace app is public: any client can pull its images without credentials. Set allow_public_namespaces = true to accept it."

#### Scenario: Public accepted and warned
- **WHEN** `is_public = true` and `allow_public_namespaces = true`
- **THEN** the namespace is planned public and the `public_namespaces` check reports "A namespace is public: any client can pull its images without credentials."

#### Scenario: Private is silent
- **WHEN** every namespace is private
- **THEN** the `public_namespaces` check reports nothing

### Requirement: Visibility and description change in place
Changing `description` or `is_public` SHALL update the namespace in place; changing the effective `name` or `region` replaces it (and the images it holds), which the plan shows as `forces replacement`.

#### Scenario: Make private
- **WHEN** a public namespace is set back to `is_public = false`
- **THEN** the plan updates it in place

### Requirement: Destructive edits documented
Renaming a `namespaces` map key replaces the namespace and deletes its images, even when `name` is pinned (the resource address changes). The README and the `namespaces` description SHALL say so and show a `moved {}` block for renaming a key safely.

#### Scenario: Documentation
- **WHEN** a reader looks up renaming a namespace key
- **THEN** the image deletion and the `moved { from = ...this["old"], to = ...this["new"] }` remedy are stated
