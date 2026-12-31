#!/usr/bin/env bats
load test_helper

@test "no arguments prints usage instructions" {
  repo_run git-secrets
  [ $status -eq 0 ]
  [ $(expr "${lines[0]}" : "usage: git secrets") -ne 0 ]
}

@test "-h prints help" {
  repo_run git-secrets -h
  [ $(expr "${lines[0]}" : "usage: git secrets") -ne 0 ]
}

@test "Invalid scan filename fails" {
  repo_run git-secrets --scan /path/to/not/there
  [ $status -eq 2 ]
  echo "$output" | grep "No such file"
}

@test "Does not require secrets" {
  git config --unset-all secrets.patterns || true
  repo_run git-secrets --scan $BATS_TEST_FILENAME
  [ $status -eq 0 ]
}

@test "No prohibited matches exits 0" {
  echo 'it is ok' > "$BATS_TMPDIR/test.txt"
  repo_run git-secrets --scan "$BATS_TMPDIR/test.txt"
  [ $status -eq 0 ]
}

@test "Scans all files when no file provided" {
  setup_bad_repo
  repo_run git-secrets --scan
  [ $status -eq 1 ]
}

@test "Scans all files including history" {
  setup_bad_repo
  repo_run git-secrets --scan-history
  [ $status -eq 1 ]
}

@test "Scans all files when no file provided with secret in history" {
  setup_bad_repo_history
  repo_run git-secrets --scan
  [ $status -eq 0 ]
}

@test "Scans all files including history with secret in history" {
  setup_bad_repo_history
  repo_run git-secrets --scan-history
  [ $status -eq 1 ]
}

@test "Scans history with secrets distributed among branches in history" {
  cd $TEST_REPO
  echo '@todo' > $TEST_REPO/history_failure.txt
  git add -A
  git commit -m "Testing history"
  echo 'todo' > $TEST_REPO/history_failure.txt
  git add -A
  git commit -m "Testing history"
  git checkout -b testbranch
  echo '@todo' > $TEST_REPO/history_failure.txt
  git add -A
  git commit -m "Testing history"
  git checkout master
  cd -
  repo_run git-secrets --scan-history
  [ $status -eq 1 ]
}

@test "Scans recursively" {
  setup_bad_repo
  mkdir -p $TEST_REPO/foo/bar/baz
  echo '@todo more stuff' > $TEST_REPO/foo/bar/baz/data.txt
  repo_run git-secrets --scan -r $TEST_REPO/foo
  [ $status -eq 1 ]
}

@test "Scans recursively only if -r is given" {
  setup_bad_repo
  mkdir -p $TEST_REPO/foo/bar/baz
  echo '@todo more stuff' > $TEST_REPO/foo/bar/baz/data.txt
  repo_run git-secrets --scan $TEST_REPO/foo
  [ $status -eq 0 ]
}

@test "Excludes allowed patterns from failures" {
  git config --add secrets.patterns 'foo="baz{1,5}"'
  git config --add secrets.allowed 'foo="bazzz"'
  echo 'foo="bazzz" is ok because 3 "z"s' > "$BATS_TMPDIR/test.txt"
  repo_run git-secrets --scan "$BATS_TMPDIR/test.txt"
  [ $status -eq 0 ]
  echo 'This is NOT: ok foo="bazzzz"' > "$BATS_TMPDIR/test.txt"
  repo_run git-secrets --scan "$BATS_TMPDIR/test.txt"
  [ $status -eq 1 ]
}

@test "Prohibited matches exits 1" {
  file="$TEST_REPO/test.txt"
  echo '@todo stuff' > $file
  echo 'this is forbidden right?' >> $file
  repo_run git-secrets --scan $file
  [ $status -eq 1 ]
  [ "${lines[0]}" == "$file:1:@todo stuff" ]
  [ "${lines[1]}" == "$file:2:this is forbidden right?" ]
}

@test "Only matches on word boundaries" {
  file="$TEST_REPO/test.txt"
  # Note that the following does not match as it is not a word.
  echo 'mesa Jar Jar Binks' > $file
  # The following do match because they are in word boundaries.
  echo 'foo.me' >> $file
  echo '"me"' >> $file
  repo_run git-secrets --scan $file
  [ $status -eq 1 ]
  [ "${lines[0]}" == "$file:2:foo.me" ]
  [ "${lines[1]}" == "$file:3:\"me\"" ]
}

@test "Can scan from stdin using -" {
  echo "foo" | "${BATS_TEST_DIRNAME}/../git-secrets" --scan -
  echo "me" | "${BATS_TEST_DIRNAME}/../git-secrets" --scan - && exit 1 || true
}

@test "installs hooks for repo" {
  setup_bad_repo
  repo_run git-secrets --install $TEST_REPO
  [ -f $TEST_REPO/.git/hooks/pre-commit ]
  [ -f $TEST_REPO/.git/hooks/prepare-commit-msg ]
  [ -f $TEST_REPO/.git/hooks/commit-msg ]
}

@test "fails if hook exists and no -f" {
  repo_run git-secrets --install $TEST_REPO
  repo_run git-secrets --install $TEST_REPO
  [ $status -eq 1 ]
}

@test "Overwrites hooks if -f is given" {
  repo_run git-secrets --install $TEST_REPO
  repo_run git-secrets --install -f $TEST_REPO
  [ $status -eq 0 ]
}

@test "installs hooks for repo with Debian style directories" {
  setup_bad_repo
  mkdir $TEST_REPO/.git/hooks/pre-commit.d
  mkdir $TEST_REPO/.git/hooks/prepare-commit-msg.d
  mkdir $TEST_REPO/.git/hooks/commit-msg.d
  run git-secrets --install $TEST_REPO
  [ -f $TEST_REPO/.git/hooks/pre-commit.d/git-secrets ]
  [ -f $TEST_REPO/.git/hooks/prepare-commit-msg.d/git-secrets ]
  [ -f $TEST_REPO/.git/hooks/commit-msg.d/git-secrets ]
}

@test "installs hooks to template directory" {
  setup_bad_repo
  run git-secrets --install $TEMPLATE_DIR
  [ $status -eq 0 ]
  run git init --template $TEMPLATE_DIR
  [ $status -eq 0 ]
  [ -f "${TEST_REPO}/.git/hooks/pre-commit" ]
  [ -f "${TEST_REPO}/.git/hooks/prepare-commit-msg" ]
  [ -f "${TEST_REPO}/.git/hooks/commit-msg" ]
}

@test "Scans using keys from credentials file" {
  echo 'aws_access_key_id = abc123' > $BATS_TMPDIR/test.ini
  echo 'aws_secret_access_key=foobaz' >> $BATS_TMPDIR/test.ini
  echo 'aws_access_key_id = "Bernard"' >> $BATS_TMPDIR/test.ini
  echo 'aws_secret_access_key= "Laverne"' >> $BATS_TMPDIR/test.ini
  echo 'aws_access_key_id= Hoagie+man' >> $BATS_TMPDIR/test.ini
  cd $TEST_REPO
  run git secrets --aws-provider $BATS_TMPDIR/test.ini
  [ $status -eq 0 ]
  echo "$output" | grep -F "foobaz"
  echo "$output" | grep -F "abc123"
  echo "$output" | grep -F "Bernard"
  echo "$output" | grep -F "Laverne"
  echo "$output" | grep -F 'Hoagie\+man'
  run git secrets --add-provider -- git secrets --aws-provider $BATS_TMPDIR/test.ini
  [ $status -eq 0 ]
  echo '(foobaz) test' > $TEST_REPO/bad_file
  echo "abc123 test" >> $TEST_REPO/bad_file
  echo 'Bernard test' >> $TEST_REPO/bad_file
  echo 'Laverne test' >> $TEST_REPO/bad_file
  echo 'Hoagie+man test' >> $TEST_REPO/bad_file
  repo_run git-secrets --scan $TEST_REPO/bad_file
  [ $status -eq 1 ]
  echo "$output" | grep "foobaz"
  echo "$output" | grep "abc123"
  echo "$output" | grep "Bernard"
  echo "$output" | grep "Laverne"
  echo "$output" | grep -F 'Hoagie+man'
}

@test "Lists secrets for a repo" {
  repo_run git-secrets --list
  [ $status -eq 0 ]
  echo "$output" | grep -F 'secrets.patterns @todo'
  echo "$output" | grep -F 'secrets.patterns forbidden|me'
}

@test "Adds secrets to a repo and de-dedupes" {
  repo_run git-secrets --add 'testing+123'
  [ $status -eq 0 ]
  repo_run git-secrets --add 'testing+123'
  [ $status -eq 1 ]
  repo_run git-secrets --add --literal 'testing+abc'
  [ $status -eq 0 ]
  repo_run git-secrets --add -l 'testing+abc'
  [ $status -eq 1 ]
  repo_run git-secrets --list
  echo "$output" | grep -F 'secrets.patterns @todo'
  echo "$output" | grep -F 'secrets.patterns forbidden|me'
  echo "$output" | grep -F 'secrets.patterns testing+123'
  echo "$output" | grep -F 'secrets.patterns testing\+abc'
}

@test "Adds allowed patterns to a repo and de-dedupes" {
  repo_run git-secrets --add -a 'testing+123'
  [ $status -eq 0 ]
  repo_run git-secrets --add --allowed 'testing+123'
  [ $status -eq 1 ]
  repo_run git-secrets --add -a -l 'testing+abc'
  [ $status -eq 0 ]
  repo_run git-secrets --add -a -l 'testing+abc'
  [ $status -eq 1 ]
  repo_run git-secrets --list
  echo "$output" | grep -F 'secrets.patterns @todo'
  echo "$output" | grep -F 'secrets.patterns forbidden|me'
  echo "$output" | grep -F 'secrets.allowed testing+123'
  echo "$output" | grep -F 'secrets.allowed testing\+abc'
}

@test "Empty lines must be ignored in .gitallowed files" {
  setup_bad_repo
  echo '' >> $TEST_REPO/.gitallowed
  repo_run git-secrets --scan
  [ $status -eq 1 ]
}

@test "Comment lines must be ignored in .gitallowed files" {
  setup_bad_repo_with_hash
  repo_run git-secrets --scan
  [ $status -eq 1 ]
  echo '#hash' > $TEST_REPO/.gitallowed
  repo_run git-secrets --scan
  [ $status -eq 1 ]
  echo 'hash' > $TEST_REPO/.gitallowed
  repo_run git-secrets --scan
  [ $status -eq 0 ]
}

@test "Scans all files and allowing none of the bad patterns in .gitallowed" {
  setup_bad_repo
  echo 'hello' > $TEST_REPO/.gitallowed
  repo_run git-secrets --scan
  [ $status -eq 1 ]
}

@test "Scans all files and allowing all bad patterns in .gitallowed" {
  setup_bad_repo
  echo '@todo' > $TEST_REPO/.gitallowed
  echo 'forbidden' >> $TEST_REPO/.gitallowed
  echo 'me' >> $TEST_REPO/.gitallowed
  repo_run git-secrets --scan
  [ $status -eq 0 ]
}

@test "Adds common AWS patterns" {
  repo_run git config --unset-all secrets
  repo_run git-secrets --register-aws
  git config --local --get secrets.providers
  repo_run git-secrets --list
  echo "$output" | grep -F '(A3T[A-Z0-9]|AKIA|AGPA|AIDA|AROA|AIPA|ANPA|ANVA|ASIA)[A-Z0-9]{16}'
  echo "$output" | grep "AKIAIOSFODNN7EXAMPLE"
  echo "$output" | grep "wJalrXUtnFEMI/K7MDENG/bPxRfiCYEXAMPLEKEY"
  echo "$output" | grep -F 'ABSK[A-Za-z0-9+/]{109,}=*'
  echo "$output" | grep -F 'bedrock-api-key-YmVkcm9jay5hbWF6b25hd3MuY29t'
}

@test "Adds providers" {
  repo_run git-secrets --add-provider -- echo foo baz bar
  [ $status -eq 0 ]
  repo_run git-secrets --add-provider -- echo bam
  [ $status -eq 0 ]
  repo_run git-secrets --list
  echo "$output" | grep -F 'echo foo baz bar'
  echo "$output" | grep -F 'echo bam'
  echo 'foo baz bar' > $TEST_REPO/bad_file
  echo 'bam' >> $TEST_REPO/bad_file
  repo_run git-secrets --scan $TEST_REPO/bad_file
  [ $status -eq 1 ]
  echo "$output" | grep -F 'foo baz bar'
  echo "$output" | grep -F 'bam'
}

@test "Strips providers that return nothing" {
  repo_run git-secrets --add-provider -- 'echo'
  [ $status -eq 0 ]
  repo_run git-secrets --add-provider -- 'echo 123'
  [ $status -eq 0 ]
  repo_run git-secrets --list
  echo "$output" | grep -F 'echo 123'
  echo 'foo' > $TEST_REPO/bad_file
  repo_run git-secrets --scan $TEST_REPO/bad_file
  [ $status -eq 0 ]
}

@test "--recursive cannot be used with SCAN_*" {
  repo_run git-secrets --scan -r --cached
  [ $status -eq 1 ]
  repo_run git-secrets --scan -r --no-index
  [ $status -eq 1 ]
  repo_run git-secrets --scan -r --untracked
  [ $status -eq 1 ]
}

@test "--recursive can be used with --scan" {
  repo_run git-secrets --scan -r
  [ $status -eq 0 ]
}

@test "--recursive can't be used with --list" {
  repo_run git-secrets --list -r
  [ $status -eq 1 ]
}

@test "-f can only be used with --install" {
  repo_run git-secrets --scan -f
  [ $status -eq 1 ]
}

@test "-a can only be used with --add" {
  repo_run git-secrets --scan -a
  [ $status -eq 1 ]
}

@test "-l can only be used with --add" {
  repo_run git-secrets --scan -l
  [ $status -eq 1 ]
}

@test "--cached can only be used with --scan" {
  repo_run git-secrets --list --cached
  [ $status -eq 1 ]
}

@test "--no-index can only be used with --scan" {
  repo_run git-secrets --list --no-index
  [ $status -eq 1 ]
}

@test "--untracked can only be used with --scan" {
  repo_run git-secrets --list --untracked
  [ $status -eq 1 ]
}

@test "Provider secrets are never passed as child process arguments" {
  # Wrap the commands that receive patterns so every argv is logged.
  local shim_dir="${BATS_TMPDIR}/argv-shims" argv_log="${BATS_TMPDIR}/argv.log"
  local scan_tmp="${BATS_TMPDIR}/scan-tmp"
  rm -rf "${shim_dir}" "${argv_log}" "${scan_tmp}"
  mkdir -p "${shim_dir}" "${scan_tmp}"
  for cmd in git grep awk; do
    printf '#!/bin/sh\nprintf "%%s\\n" "$*" >> "%s"\nexec "%s" "$@"\n' \
      "${argv_log}" "$(command -v ${cmd})" > "${shim_dir}/${cmd}"
    chmod +x "${shim_dir}/${cmd}"
  done

  echo 'aws_access_key_id = AKIASYNTHETICKEY0001' > $BATS_TMPDIR/test.ini
  echo 'aws_secret_access_key = SyntheticSecretValue0001' >> $BATS_TMPDIR/test.ini
  cd $TEST_REPO
  git secrets --add-provider -- git secrets --aws-provider $BATS_TMPDIR/test.ini
  echo 'SyntheticSecretValue0001' > $TEST_REPO/bad_file
  git add bad_file
  git commit -m "Testing history"
  cd -

  export PATH="${shim_dir}:${PATH}" TMPDIR="${scan_tmp}"
  repo_run git-secrets --scan $TEST_REPO/bad_file   # regular grep
  [ $status -eq 1 ]
  repo_run git-secrets --scan                       # git grep
  [ $status -eq 1 ]
  repo_run git-secrets --scan --cached              # git grep with options
  [ $status -eq 1 ]
  repo_run git-secrets --scan-history               # git log + git grep
  [ $status -eq 1 ]
  # Stop logging before running assertions that themselves mention the secrets.
  export PATH="${PATH#${shim_dir}:}"
  echo "$output" | grep -F 'SyntheticSecretValue0001'

  [ -s "${argv_log}" ]
  run grep -F -e 'AKIASYNTHETICKEY0001' -e 'SyntheticSecretValue0001' "${argv_log}"
  [ $status -eq 1 ]
  # Temporary pattern files must be cleaned up.
  [ -z "$(ls -A "${scan_tmp}")" ]
}

@test "Scan history only scans revisions that change a matching line" {
  cd $TEST_REPO
  echo '@todo' > $TEST_REPO/history.txt
  git add -A
  git commit -m "Add secret"
  echo 'unrelated' > $TEST_REPO/other.txt
  git add -A
  git commit -m "Unrelated change"
  cd -
  repo_run git-secrets --scan-history
  [ $status -eq 1 ]
  # Only the commit that introduced the match is reported, not its descendant.
  [ "$(echo "$output" | grep -c 'history.txt')" -eq 1 ]
}

@test "Fails closed when the pattern file cannot be written" {
  # Simulate a write failure (e.g. ENOSPC) in the grep that fills the file.
  local shim_dir="${BATS_TMPDIR}/failing-grep"
  rm -rf "${shim_dir}" && mkdir -p "${shim_dir}"
  printf '#!/bin/sh\n[ "$1" = "-v" ] && [ "$2" = "^$" ] && exit 2\nexec "%s" "$@"\n' \
    "$(command -v grep)" > "${shim_dir}/grep"
  chmod +x "${shim_dir}/grep"
  echo '@todo' > $TEST_REPO/data.txt
  PATH="${shim_dir}:${PATH}" repo_run git-secrets --scan $TEST_REPO/data.txt
  [ $status -ne 0 ]
  echo "$output" | grep -q 'Unable to write temporary pattern file'
}
