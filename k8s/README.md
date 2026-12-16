# Deploying to Kubernetes

This directory deploys stacks to Kubernetes with a Helm chart, at <https://sul-stacks-test.stanford.edu> (`test`, in the stanford-test cluster). ArgoCD watches `main` in this repository (`k8s-deploy` until that branch merges). Credentials stay in Vault and the operator's shell; none are committed.

The VMs (stacks-stage, stacks-uat, stacks.stanford.edu) are still deployed with Capistrano, and keep their Apache and Shibboleth setup. The app supports both.

## Deploying a new commit

Pushing to `main` builds an image but deploys nothing to Kubernetes on its own. Each environment pins its image with `image.tag` in `values/<environment>.yaml`. To deploy:

1. Wait for the CI workflow's `container` job to pass on the commit. It publishes `ghcr.io/sul-dlss/stacks:sha-<40-character commit SHA>`.
2. Pin that SHA, then commit and push to `main`:

   ```sh
   k8s/bin/deploy test "$(git rev-parse origin/main)"
   git commit -am "Deploy <sha> to test" && git push
   ```

   `bin/deploy` changes only that environment's values file, and refuses a tag CI hasn't published.

The ArgoCD Application syncs automatically. ArgoCD polls the repository every few minutes; click **Refresh** on the app, or run `argocd app get stacks-test --refresh`, to pick up the change sooner. Watch the rollout with `kubectl -n stacks-test get pods -w`. Roll back by reverting the deploy commit.

Rolling updates start a new pod before stopping an old one. A stopping pod waits five seconds for the Service to stop sending it traffic, then has 60 seconds after SIGTERM to finish in-flight requests. A download that's still streaming after that is cut off.

## What it deploys

The chart in `chart/` creates:

- A **Deployment** of the web server (two replicas): the image's default command, Puma on port 3000. The startup, readiness and liveness probes use OkComputer's `GET /status`, which answers once the app has booted. It doesn't contact S3, Redis or purl, so an outage of any of them shows errors instead of taking every pod out of the Service.
- A **Service** (`ClusterIP` on port 80, plain HTTP).
- A **ListenerSet** and **HTTPRoute** that register the hostname with the cluster's shared Envoy Gateway. The F5 terminates TLS. The route has no request time limit, since downloads stream for as long as the client takes.
- A **ClientTrafficPolicy** on the ListenerSet that passes `%2F` in IIIF identifiers through unchanged (as Apache's `AllowEncodedSlashes NoDecode` did), and strips the login headers from every request (see [Login](#login)).
- When `oidc.enabled` is set, a second **HTTPRoute** and an Envoy **SecurityPolicy** for login.
- A **ConfigMap** from the `env` values, and a **PodDisruptionBudget** that keeps all but one pod running during node drains.

The root filesystem is read-only. The pods read the approved locations file (the IP addresses of each reading room) from the `stacks-locations` Secret at startup.

The chart doesn't create the Secrets; `bin/create-secrets` does.

## Login

On the VMs, Apache requires a Shibboleth login on `/auth`, `/file/auth` and `/image/iiif/auth`, and passes the user and their `eduPersonEntitlement` values to Rails. In Kubernetes, the Envoy Gateway's OIDC filter does the same with login.stanford.edu:

1. An unauthenticated request for `/auth/iiif`, `/file/auth/…` or `/image/iiif/auth/…` is redirected to login.stanford.edu. After login, it redirects back to `/oauth2/callback`, and Envoy returns the user to the page they asked for.
2. Envoy keeps the tokens in encrypted cookies. Its OIDC filter passes the decrypted ID token to its JWT filter in `X-Auth-ID-Token`, which checks the signature and allows only users whose `eduperson_entitlement` claim includes one of `oidc.allowedEntitlements`, the same groups Apache required. Everyone else gets a 403.
3. Envoy sets `X-Auth-User` (from the `email` claim) and `X-Auth-Entitlements` (the entitlements joined with commas). `WebauthController` stores both in the Rails session, as it does with Shibboleth's attributes. The ClientTrafficPolicy strips these headers and `X-Auth-ID-Token` from every incoming request before any other filter runs, so clients can't supply them. Rails reads the headers only when `Settings.auth.trust_gateway_headers` is on, which the chart sets with `route.enabled`; it's off by default, so the VMs ignore them and use only Shibboleth's `REMOTE_USER`.
4. `/auth/logout` clears the Rails session. Envoy's OIDC cookies stay until the ID token expires, so logging in again soon after doesn't ask for a password, as with Shibboleth's single sign-on session.

Until `oidc.enabled` is true, the login paths answer 503 and nobody can log in. Anonymous, location and token access all work without it. To turn login on:

1. Ask Ops for an OIDC client on spdb.stanford.edu with the redirect URL `https://<hostname>/oauth2/callback` and the `openid`, `email` and `eduperson_entitlement` scopes. Its **ID token** must carry the `email` and `eduperson_entitlement` claims, because Envoy doesn't call the userinfo endpoint. Store the secret in Vault at `puppet/application/stacks/<env>/oidc`, in the `client_secret` field.
2. Run `k8s/bin/create-secrets <env>`. It writes the secret to the `stacks-oidc` Secret as `client-secret`, where the SecurityPolicy reads it.
3. Set `oidc.clientID` and `oidc.enabled: true` in `values/<env>.yaml`. Commit and push.

## Environments

An environment is a values file, `values/<environment>.yaml`, deployed by its ArgoCD Application, `argocd/stacks-<environment>.yaml`, into the namespace `stacks-<environment>`. `bin/deploy` and `bin/create-secrets` take the environment as their first argument.

`test` uses the same services as stacks-stage (persimmon-stage, sul-purl-stage, sul-streamengine-stage, embed-stage) and shares stage's secrets in Vault. Its Rails cache is database 1 on dlss-access-redis-stage, set with `REDIS_URL` in `values/test.yaml`; stacks-stage uses database 0.

To bring up an environment for the first time:

1. Ask Ops to create the `stacks-<env>` namespace, and an ArgoCD project named `stacks-<env>` that allows `https://github.com/sul-dlss/stacks.git` as a source and that namespace as a destination. Ask which ArgoCD instance manages the cluster; if it doesn't run in that cluster, set `destination.server` in the Application to the cluster URL Ops gives.
2. Ask Ops to point the hostname at the cluster in NetDB and on the F5, and to let the namespace reach Redis, S3 (sul-weka-s3), purl, the image server and the stream server.
3. Set `KUBE_CONTEXT_<ENV>` in `k8s/.env` to that cluster's context.
4. Add the environment's Vault paths to `bin/create-secrets`, then run `k8s/bin/create-secrets <env>`.
5. Apply the Application with `kubectl apply -f k8s/argocd/stacks-<env>.yaml`, or ask Ops to.

## Requirements

- `kubectl` with access to the target namespace. The namespace must already exist.
- Vault access to the `puppet/application/stacks/…` and `puppet/application/wowza/<vm environment>/secure-token-secret` paths `bin/create-secrets` reads.
- `gh`, logged in with read access to the private `sul-dlss/puppet` repository, for the approved locations file.

## Configure

Copy `k8s/.env.example` to `k8s/.env` and fill it in. `.env` is ignored by Git and sourced by the scripts, so treat it as trusted shell code. It sets the kubectl context for each environment (`KUBE_CONTEXT_TEST`; unset uses the current context).

Log into Vault and create the Secrets:

```sh
vault login -method oidc
k8s/bin/create-secrets test
```

`bin/create-secrets <environment>` writes the credentials to the `stacks` Secret, under the names of the environment variables the app reads, and `approved_locations.yml` from Puppet to the `stacks-locations` Secret. If Vault has an OIDC client for the environment, it also writes its secret to `stacks-oidc`. Run it again after rotating a credential or changing the locations in Puppet, then restart the pods with the command it prints, because pods read both only at startup.

### Adding a secret

1. Add it to Vault, as the `content` field.
2. Read it and add it to the `stacks` Secret in `bin/create-secrets`, keyed by its environment variable (e.g. `SETTINGS__SOME__SECRET`).
3. Add that name to `stacks.secretKeys` in `chart/templates/_helpers.tpl`.

Non-secret settings go in `env` in `values/<environment>.yaml`. The [config gem](https://github.com/rubyconfig/config) reads `SETTINGS__<SECTION>__<KEY>` variables over `config/settings.yml`.

## Checking a deployment

```sh
kubectl -n stacks-test port-forward service/stacks 8080:80
curl -i http://localhost:8080/status/all
curl -i https://sul-stacks-test.stanford.edu/status/all
kubectl -n stacks-test logs deploy/stacks -f
kubectl -n stacks-test exec -it deploy/stacks -- bin/rails console
```

Location-based access depends on `request.remote_ip` being the client's address. The gateway's ClientTrafficPolicy trusts one `X-Forwarded-For` hop (the F5), and Rails trusts private-network proxies. Check that the request logs show client addresses, not the F5's.
