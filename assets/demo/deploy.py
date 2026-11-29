#!/usr/bin/env python3
"""A small example script for the demo: argparse writes the --help output."""
import argparse

p = argparse.ArgumentParser(description="Deploy the app")
p.add_argument("--verbose", action="store_true", help="print every step")
sub = p.add_subparsers(dest="cmd", title="commands")
run = sub.add_parser("run", help="deploy a release")
run.add_argument("--env", choices=["staging", "production"], help="target environment")
run.add_argument("--tag", help="image tag to deploy")
run.add_argument("--dry-run", action="store_true", help="show what would be done")
sub.add_parser("rollback", help="go back to the previous release")
sub.add_parser("status", help="show what is deployed")
args = p.parse_args()
if args.cmd == "run":
    print(f"deploying {args.tag or 'latest'} to {args.env or 'staging'}" + (" (dry run)" if args.dry_run else ""))
elif args.cmd:
    print(f"{args.cmd}: nothing to do in the demo")
else:
    p.print_help()
