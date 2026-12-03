# Data Layer

This directory contains external/device adapters (data sources, repositories) that will be implemented in future tickets.

Current structure:
- T06: Dio HTTP client and GitHub API service
- T07: Authentication repository and token management
- T08: Workflow dispatch repository
- T09: Build monitoring and artifact download
- T10: Secure storage integration
- T11: Settings persistence
- T12: Approved targets registry wiring

Each adapter will implement domain interfaces and use the core infrastructure (SecretStore, Redactor, Failures).