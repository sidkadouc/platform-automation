"""
CodeStarter – Minimal FastAPI application scaffold.
"""

from fastapi import FastAPI

app = FastAPI(
    title="CodeStarter API",
    description="Starter application for AI Landing Zone projects.",
    version="0.1.0",
)


@app.get("/health")
async def health():
    """Health check endpoint."""
    return {"status": "healthy"}


@app.get("/")
async def root():
    """Root endpoint."""
    return {"message": "Welcome to the CodeStarter API"}
