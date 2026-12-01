# The API-layer mock

## Contents

- [What this flavor is for](#what-this-flavor-is-for)
- [The mock, kept generic](#the-mock-kept-generic)
- [What the OData provider asks of the mock](#what-the-odata-provider-asks-of-the-mock)
- [Endpoints, authentication and the scheduled part](#endpoints-authentication-and-the-scheduled-part)
- [The at-request call from a template](#the-at-request-call-from-a-template)
- [Label the mock](#label-the-mock)
- [Prove it](#prove-it)

> A fourth flavor beside the DB-staged mock ([mock-deltas.md](mock-deltas.md)), the two-directional
> mock ([two-way-mock.md](two-way-mock.md)) and live BC: the platform reaches the customer's systems
> only through an API layer of their own, and the demo shows that working before those APIs exist.
> Loaded from the SKILL.md "Where to find things" table. Facts are from DW 10.30.8.

## What this flavor is for

Some architectures put an API layer (a gateway that takes a key on every call) between the platform
and the ERP, finance and data services behind it. The staged mocks show data that is already in the
database; this flavor shows calls **leaving** the platform. Two beats carry it: a scheduled OData
activity that brings data in through an endpoint, and a request-time call from a template that shows
a live figure on the page. Everything on the Dynamicweb side is real configuration: endpoints, an
endpoint collection, activities and one template. Only the API layer is mocked.

## The mock, kept generic

The mock is any small web app that answers the calls below. What the demo needs from it:

- **Its own host name and certificate, separate from the demo site**, never a file served by the
  site itself, so every endpoint points at another origin the way the real layer will.
- **It refuses a call without the key** (401). That refusal is what proves the endpoint
  authentication is carried, not assumed.
- **A page that lists calls as they arrive** and lets the presenter change the data behind an API,
  so the audience sees the call and its effect.
- **It is seeded from the site.** Export what the site already holds into the mock's data before the
  first run, so the first activity run is a zero diff and the presenter's change is the only one.
  Re-seeding is part of the demo's reset.

## What the OData provider asks of the mock

Read from the shipped OData provider (`ODataProvider`, `ODataSourceReader`):

| The provider sends | The mock must answer |
|---|---|
| `GET <entity url>?$top=1` before every run | JSON carrying `@odata.context` that points at a reachable `$metadata`. It is the readiness probe and the metadata discovery in one; without the context the provider tries `<url>/../$metadata`. A failing probe holds the run queue (dw-integration-framework, Pitfalls). |
| `GET $metadata` | An EDMX document with an `EntityType`, its `Key`, and an `EntityContainer` with an `EntitySet` per entity. |
| Header `prefer: odata.maxpagesize=<n>` | Pages of at most `n` rows, each but the last carrying `@odata.nextLink`, which the provider follows. |
| `$select` | Only the mapped columns. |
| `$filter` | The mapping's conditionals combined with the endpoint's own `$filter` query parameter. |

Measured against a mock on the same machine: 6,420 rows in 7 pages of 1,000 landed in 1.2 to 2.7 s.

## Endpoints, authentication and the scheduled part

1. One endpoint collection for the API layer, one endpoint per API, named so the mock is visible
   (below).
2. Authentication: inline authentication on MCP `save_integration_endpoint` lands on one endpoint
   only. Put it on every endpoint or on the collection, exactly as
   [dw-integration-framework](../../dw-integration-framework/SKILL.md) "Setting Up Activities via
   MCP Tools" (Endpoints) says. Assert: `test_integration_endpoint` answers `succeeded: true` for
   every endpoint.
3. The scheduled part is an OData-source activity per entity into the provider that owns it, built
   by the endpoint-driven flow in the same skill. An activity that writes stock names the stock
   service classes on its Cache tab
   ([provider-behaviour.md](../../dw-integration-framework/references/provider-behaviour.md#ecomprovider-as-a-destination)),
   or the storefront keeps the old figure.

## The at-request call from a template

Call the API through the platform's endpoint management (`Dynamicweb.DataIntegration.EndpointManagement`),
not through an `HttpClient` hard-coded in the template: the URL and the credential then stay in
Integration > Endpoints, where the real layer will replace them.

1. `new EndpointService().GetEndpoints()` and pick the endpoint by `Name`.
2. `endpoint.Clone()` (a memberwise copy) and set `Id = 0` on the copy. `FullUrl` appends the
   stored active query parameters of the endpoint with that `Id`, so a copy that keeps the id sends
   the stored sample parameters along. The copy is never saved.
3. Set `Url` on the copy to the request's address.
4. Call `Execute(Endpoint endpoint, TimeSpan requestTimeout, string requestBody)` with a short
   timeout, inside `try`/`catch`. A non-2xx answer throws `HttpRequestException` with
   `<reason> Response: <body>`; on any failure leave the block out of the page.
5. Authentication still resolves: the copy keeps the collection, and an endpoint without its own
   authentication falls back to the collection's.

Measured: 13 to 126 ms per call against a mock on the same machine. The template is the only code
in this flavor; record it as the customisations ledger asks
([dw-demo-base/references/customisations.md](../../dw-demo-base/references/customisations.md)).

## Label the mock

Name every mock as one: the endpoint collection, each endpoint, the activities and their
descriptions. Say on the demo page what is real (the Dynamicweb configuration and the calls it
makes) and what is mocked (the API layer and the data behind it).

## Prove it

A verify script carries these checks, all of which must pass before the demo is shown:

| Check | Pass when |
|---|---|
| Key enforced | A call to the mock without the key answers 401 |
| Endpoints | `test_integration_endpoint` answers `succeeded: true` for every endpoint |
| First run | After a run, each staging or destination table equals the seed |
| Scheduled change | A figure changed in the mock reaches the storefront after the activities run |
| At-request call | Signed in, the block shows the same amount as the shop price; anonymous, the block is absent |
| Live flag | A flag flipped in the mock shows on the next page view with no import in between |
| Reset | The reset restores the first state, the mock's seed included |
