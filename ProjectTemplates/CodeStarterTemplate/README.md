# CodeStarter

Application code repository — scaffolded by the AI Landing Zone platform.

## Structure

```
├── main.py                  # FastAPI application entry point
├── requirements.txt         # Python dependencies
├── Dockerfile               # Container image definition
├── azure-pipelines.yaml     # CI/CD pipeline (gitflow)
├── tests/
│   └── test_main.py         # Unit tests
└── README.md
```

## Local Development

```bash
python -m venv .venv
source .venv/bin/activate        # Linux/macOS
# .venv\Scripts\Activate.ps1    # Windows

pip install -r requirements.txt
uvicorn main:app --reload --port 8080
```

## Gitflow Branching

| Branch       | Environment | Trigger         |
|------------- |------------ |---------------- |
| `develop`    | DEV         | Merge to develop |
| `release/*`  | PRE-PROD    | Merge to release branch |
| `main`       | PROD        | Merge to main (with approval) |

### Workflow

1. Create a feature branch from `develop`
2. Open a PR → `develop` (triggers Build & Test)
3. Merge → deploys to **DEV**
4. Create `release/x.y.z` from `develop` → deploys to **PRE-PROD**
5. Merge `release/x.y.z` → `main` → deploys to **PROD** (requires approval)
