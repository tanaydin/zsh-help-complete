#!/usr/bin/env python3
"""A small example script for the demo: argparse writes the --help output."""
import argparse

p = argparse.ArgumentParser(description="Deploy the app")
p.add_argument("--env", choices=["staging", "production"], help="target environment")
p.add_argument("--tag", help="image tag to deploy")
p.add_argument("--dry-run", action="store_true", help="show what would be done")
p.add_argument("--rollback", action="store_true", help="go back to the previous release")
p.add_argument("--verbose", action="store_true", help="print every step")
args = p.parse_args()
print(f"deploying {args.tag or 'latest'} to {args.env or 'staging'}" + (" (dry run)" if args.dry_run else ""))
