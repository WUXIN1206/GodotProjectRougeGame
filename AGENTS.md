# Godot Project Instructions

## 1. Project Development

### 1.1 Development

- Project uses Godot 4.7.2
- Use GDScript unless specified otherwise.
- Follow Godot 4.7.2 APIs and syntax.
- Use static typing where practical.
- Keep scenes and scripts modular.

### 1.2 Rules

- Do not delete scenes or resources without approval.
- Do not rename nodes referenced by scripts without updating their references.
- Preserve existing project architecture.
- Do not modify unrelated files.

## 2. Godot MCP Usage Guidelines

### 2.1 Tool Selection Principles

- Prefer local file tools for routine GDScript development, project file analysis, and cross-file refactoring.
- Prefer Godot MCP for real-time editor state inspection, scene tree inspection, node properties, and scene operations.
- Prefer Godot MCP for running the game, capturing screenshots, retrieving debugging information, and simulating input.
- Static code validation may be performed in conjunction with Godot command-line tools.
- Do not use MCP merely for the sake of using it. Select the most appropriate tool based on the task requirements.

### 2.2 MCP Permissions and Network Security

- MCP services must be used exclusively within the local development environment.
- Do not expose MCP services to the public internet.
- Do not enable additional MCP services or expand access permissions without user approval.
- Obtain explicit user approval before using unrestricted MCP code execution capabilities, untrusted custom tools, or destructive batch operations.
- Routine project development, local command-line operations, and non-destructive validation may proceed within the scope of the user's request and configured permissions.

### 2.3 Editor Operation Safety

- Check the editor state and unsaved changes before modifying any scene.
- Use a single editing mechanism for each scene during a modification operation.
- Before switching between local file tools and MCP for the same scene, ensure that the editor and on-disk files are synchronized and that no conflicting unsaved changes exist.
- Do not overwrite or discard unsaved editor changes without user approval.
- Obtain explicit user approval before deleting existing user-created nodes, scenes, or resources, or performing destructive or large-scale scene refactoring.
- Temporary nodes and resources created during the current task may be removed without additional approval, provided they are not referenced by existing project content.
- Do not save scenes containing temporary test nodes without user approval.
- Do not modify the MCP plugin's source code or configuration without user approval.

### 2.4 Runtime Testing

- After launching the game, first verify that the runtime debugging session has been successfully established.
- If the initial runtime connection times out, perform no more than three retry attempts.
- If all retries fail, report the connection failure and continue with available non-runtime validation methods.
- Clearly identify any runtime functionality that remains unverified.
- Prefer actual input simulation when testing interactive functionality.
- Do not falsify successful interaction tests by directly modifying runtime properties or invoking target methods.
- Validate test results using appropriate evidence, including node properties, logs, screenshots, and runtime state where applicable.
- Use multiple independent verification methods when necessary.
- Stop game instances launched by the agent after testing is complete, unless the user requests that they remain running.
- Do not stop user-started game instances or existing debugging sessions without user approval.

## 3. File Integrity

- Do not modify project files during read-only tasks.
- Inspect the Git working tree before making changes when Git is available.
- Preserve all existing user modifications.
- Review the relevant Git diff after completing modifications to identify unintended changes.
- Record scene file hashes before and after tests that are expected to leave scene files unchanged, when appropriate.
- Report any unexpected automatic scene saves, UID changes, or reserialization.
- Do not revert or overwrite the user's existing uncommitted changes without approval.
- Do not use destructive Git commands to restore the project state.

## 4. Validation and Reporting

### 4.1 Validation

- Check scripts for syntax errors.
- Validate scene and resource references.
- Report what was tested and what was not.
- Do not claim a feature works without verification.

### 4.2 Testing and Reporting Requirements

Upon completion of each development task, provide a report covering:

- Files created and modified.
- Functionality implemented.
- Testing tools actually invoked.
- Test results and error messages.
- Functionality that remains unverified.
- Items requiring manual verification by the user.

Do not confuse tool availability or successful tool execution with successful verification of game functionality.

## 5. Language Requirements

- Use Simplified Chinese for user-facing development explanations, implementation summaries, testing reports, and error explanations.
- Preserve original error messages, API names, file paths, and technical identifiers when necessary.
- Follow the existing project's naming and code comment conventions.
