#!/usr/bin/env bats
load test_helper

@test "Invalid allowed pattern fails a file scan" {
  setup_bad_repo
  git config --add secrets.allowed '('
  repo_run git-secrets --scan "$TEST_REPO/data.txt"
  [ "$status" -gt 1 ]
}

@test "Invalid allowed pattern fails a repository scan" {
  setup_bad_repo
  git config --add secrets.allowed '('
  repo_run git-secrets --scan
  [ "$status" -gt 1 ]
}

@test "Invalid allowed pattern fails a staged scan" {
  setup_bad_repo
  git config --add secrets.allowed '('
  repo_run git-secrets --scan --cached
  [ "$status" -gt 1 ]
}

@test "Invalid allowed pattern fails a history scan" {
  setup_bad_repo_history
  git config --add secrets.allowed '('
  repo_run git-secrets --scan-history
  [ "$status" -gt 1 ]
}

@test "Invalid gitallowed pattern fails a scan" {
  setup_bad_repo
  echo '(' > "$TEST_REPO/.gitallowed"
  repo_run git-secrets --scan
  [ "$status" -gt 1 ]
}

@test "Invalid allowed pattern fails a standard input scan" {
  git config --add secrets.allowed '('
  run bash -c 'printf "%s\n" "@todo" | "$1" --scan -' _ "${BATS_TEST_DIRNAME}/../git-secrets"
  [ "$status" -gt 1 ]
}

@test "Invalid allowed pattern prevents committing prohibited file contents" {
  setup_bad_repo
  git config --add secrets.allowed '('
  repo_run git-secrets --install "$TEST_REPO"
  [ "$status" -eq 0 ]
  run git commit -m 'Test commit'
  [ "$status" -ne 0 ]
  [[ "$output" == *"grep:"* ]]
  run git rev-parse --verify HEAD
  [ "$status" -ne 0 ]
}

@test "Invalid allowed pattern prevents committing a prohibited message" {
  setup_good_repo
  git config --add secrets.allowed '('
  repo_run git-secrets --install "$TEST_REPO"
  [ "$status" -eq 0 ]
  run git commit -m '@todo in the message'
  [ "$status" -ne 0 ]
  [[ "$output" == *"grep:"* ]]
  run git rev-parse --verify HEAD
  [ "$status" -ne 0 ]
}
