#!/usr/bin/env bash
# This Source Code Form is subject to the terms of the Mozilla Public
# License, v. 2.0. If a copy of the MPL was not distributed with this
# file, You can obtain one at https://mozilla.org/MPL/2.0/.

set -euo pipefail
IFS=$'\n\t'

RULESET_TEMPLATE="ruleset.json"

function close {
    require_arg_count 1 $@
    repo="$1"

    # The ruleset is quite large, so we store it in a sepate JSON file. We use
    # the --compact-output flag to remove indentation and whitespace of the
    # JSON, otherwise the GitHub API complains.
    ruleset="$(jq --compact-output . "$RULESET_TEMPLATE")"

    # If the ruleset exists already we should override it with what we expect,
    # to prevent the configuration on GitHub to drift.
    existing="$(get_existing_ruleset "$repo")"
    if [[ "$existing" != "" ]]; then
        api PUT "repos/$repo/rulesets/$existing" -d "$ruleset" >/dev/null
    else
        api POST "repos/$repo/rulesets" -d "$ruleset" >/dev/null
    fi

    echo "The gate is now $(fmt_bold_red CLOSED) in $(fmt_cyan "$repo")."
    echo -n "You can allow individual PRs to be merged with: "
    echo    "$(fmt_purple "./gated.sh bypass $repo PR_NUMBER")"
}

function open {
    require_arg_count 1 $@
    repo="$1"

    existing="$(get_existing_ruleset "$repo")"
    if [[ "$existing" != "" ]]; then
        api DELETE "repos/$repo/rulesets/$existing" >/dev/null
    fi

    echo "The gate is now $(fmt_bold_green OPEN) in $(fmt_cyan "$repo")."
}

function status {
    require_arg_count 1 $@
    repo="$1"

    existing="$(get_existing_ruleset "$repo")"
    if [[ "$existing" != "" ]]; then
        echo "The gate is $(fmt_bold_red CLOSED) in $(fmt_cyan "$repo")."
    else
        echo "The gate is $(fmt_bold_green OPEN) in $(fmt_cyan "$repo")."
    fi
}

function bypass {
    require_arg_count 2 $@
    repo="$1"
    pr="$2"

    commit="$(api GET "repos/$repo/pulls/$pr" | jq -r .head.sha)"
    username="$(api GET user | jq -r .login)"

    # The jq rule is not great, but with this we have a single source of truth
    # for the status name, which is nice.
    status_name="$(cat "$RULESET_TEMPLATE" | jq -r '.rules[]
        | select(.type == "required_status_checks")
        | .parameters.required_status_checks[0].context')"

    description="This PR can be merged with a closed gate. "
    description+="Bypass approved by @$username."

    # Use jq to construct the JSON body. We *could* manually write the JSON
    # here, but the GitHub API requires the input JSON to be in compact form,
    # and writing a compact JSON string in bash is kinda annoying.
    body="$(
        jq --null-input --compact-output '$ARGS.named' \
            --arg state "success" \
            --arg context "$status_name" \
            --arg target_url "https://github.com/oxidecomputer/gated" \
            --arg description "$description"
    )"
    api POST "repos/$repo/statuses/$commit" -d "$body" >/dev/null

    echo -n "Commit $(fmt_cyan "$commit") of PR $(fmt_cyan "$repo#$pr") can "
    echo    "now be merged with the closed gate."
    echo -n "$(fmt_bold_yellow "Warning:") you will need to run the command "
    echo    "again if commits are pushed to the PR."
}

function get_existing_ruleset {
    repo="$1"

    rule_name="$(jq -r .name "$RULESET_TEMPLATE")"

    # This doesn't handle the case where there are more than 100 rulesets in a
    # repository. I don't think we'll ever get that many, and I don't want to
    # do pagination in bash.
    api GET "repos/$repo/rulesets?per_page=100&include_parents=false" \
        | jq -r '.[] | select(.name == "'"$rule_name"'") | .id'
}

function api {
    method="$1"; shift
    url="$1"; shift

    # Only add a domain name if an absolute URL is not provided.
    if [[ "$url" != "https://"* ]]; then
        url="https://api.github.com/$url"
    fi

    # There are multiple environment variables commonly used for GitHub tokens.
    if [[ "${GITHUB_TOKEN-}" != "" ]]; then
        token="$GITHUB_TOKEN"
    elif [[ "${GH_TOKEN-}" != "" ]]; then
        token="$GH_TOKEN"
    else
        echo "$(fmt_bold_red "Error:") couldn't find any GitHub token!" >&2
        echo -n "You can put the token in $(fmt_purple '$GITHUB_TOKEN') " >&2
        echo    "or $(fmt_purple '$GH_TOKEN')." >&2
        exit 1
    fi

    set +e
    response="$(
        curl \
            --fail-with-body \
            --silent \
            --request "$method" \
            --header "Authorization: token $token" \
            --header "User-Agent: https://github.com/oxidecomputer/gated" \
            --header "X-GitHub-Api-Version: 2026-03-10" \
            "$url" $@
    )"
    code="$?"
    set -e

    if [[ "$code" -eq 0 ]]; then
        printf '%s' "$response"
    else
        # Try to pretty print the error as JSON.
        message="$(echo "$response" | jq . 2>/dev/null || echo "$response")"

        echo "$(fmt_bold_red "Error:") request to GitHub failed" >&2
        echo "Request: $method $url" >&2
        echo "Response: $message" >&2
        exit 1
    fi
}

function require_arg_count {
    count=$1; shift

    if [[ "$#" -ne "$count" ]]; then
        echo "$(fmt_bold_red "Error:") expected $count arguments, found $#" >&2
        exit 1
    fi
}

function fmt_cyan { echo -e "\e[96m$@\e[0m"; }
function fmt_purple { echo -e "\e[95m$@\e[0m"; }
function fmt_bold_green { echo -e "\e[1;92m$@\e[0m"; }
function fmt_bold_red { echo -e "\e[1;91m$@\e[0m"; }
function fmt_bold_yellow { echo -e "\e[1;93m$@\e[0m"; }

command="${1-}"; shift || true
case "$command" in
    open)
        open $@
        ;;
    close)
        close $@
        ;;
    status)
        status $@
        ;;
    bypass)
        bypass $@
        ;;
    "")
        echo "gated: close the gate in a GitHub repository"
        echo
        echo "$0 open $(fmt_purple "<repo>")"
        echo "$0 close $(fmt_purple "<repo>")"
        echo "$0 status $(fmt_purple "<repo>")"
        echo "$0 bypass $(fmt_purple "<repo>") $(fmt_purple "<pr>")" 
        ;;
    *)
        echo "$(fmt_bold_red "Error:") unknown command: $command" >&2
        exit 1
        ;;
esac
