Render the chart with your real override values, then check the output. With default values only, the duplicate usually doesn't appear.

**1. Find both kinds of duplicate** (uses the script from the project)

```
helm template demo ./your-chart -f your-values.yaml > out.yaml
python3 scripts/check_duplicates.py out.yaml
```

It prints the line numbers of any duplicates, or `OK no duplicate keys`. It needs PyYAML (`pip install pyyaml`).

**2. Without the script, for repeated keys like `team:`**

```
yamllint -d "{rules: {key-duplicates: enable}}" out.yaml
```

This won't catch repeated env names, because those are valid YAML.

**3. Repeated env names, tested against your cluster**

```
kubectl apply --server-side --dry-run=server -f out.yaml
```

Nothing gets changed. Look for `duplicate entries for key [name="..."]`. You may also see field conflict errors if Helm already manages the release; those are a separate issue.

**4. What's already deployed**

```
helm get manifest RELEASE -n NAMESPACE > live.yaml
python3 scripts/check_duplicates.py live.yaml
```

**5. Find the cause in the helper**

```
grep -rn -A15 "define" your-chart/templates/_helpers.tpl
```

Look for a hardcoded key followed by `toYaml .Values...` in the same block. Also check for templates that include both `labels` and `selectorLabels` in one place, since `labels` often already contains the selector ones.

Don't rely on `helm lint` for this: from Helm 3's source, it reads YAML leniently, so it can pass a chart with duplicates.

Start with step 1. If it reports something, paste the output and your `_helpers.tpl` here and I'll show you the exact lines to change.The updated `helm-duplicate-keys-demo.zip` adds three new ways to see what the templates generate, plus a README section with eight commands you can point at your own chart. As before, I tested these with a stand-in renderer, not real Helm, so line numbers will shift slightly on your machine.

**New `demo.sh` modes**

- `./demo.sh show` prints the rendered YAML with line numbers and marks each duplicate:

  ```
   8    team: platform   <-- first defined here
   9    tier: backend
  10    team: "payments"   <-- DUPLICATE of line 8
  ```

- `./demo.sh helpers` prints only the raw text each helper produces. A new `templates/debug-helpers.yaml` puts it in a ConfigMap as a plain string, so you can read it even when it's invalid YAML. You can copy that file into your own chart and change the helper names.
- `./demo.sh diff` compares the broken render with the fixed one.

**Plain Helm commands (in the README)**

- One template only: `helm template ... --show-only templates/deployment.yaml`
- When Helm fails with a YAML parse error: add `--debug` to print the generated text anyway.
- What an upgrade would send: `helm upgrade --install ... --dry-run --debug`
- What's deployed now: `helm get manifest RELEASE`, and `helm get values RELEASE --all` for the values behind it.
- Quick search: `grep -n "team:" out.yaml` lists every line that sets one key.

**One trap:** don't look for repeated label keys with `kubectl get -o yaml`. The cluster only stores one of them, so the duplicate has already vanished. Repeated env names do still show there.
