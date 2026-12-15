# Autotouch Raku SDK

[![CI](https://github.com/Autotouch-AI/autotouch-raku/actions/workflows/ci.yml/badge.svg)](https://github.com/Autotouch-AI/autotouch-raku/actions/workflows/ci.yml)
[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](LICENSE)

Official Raku SDK for [Autotouch AI](https://www.autotouch.ai).

Autotouch is the AI-first sales engagement platform for growing sales teams. AI agents research accounts, find verified emails and mobiles, build sequences, and queue parallel-dialer calls. Reps approve every email and message before it goes out, and have the conversations.

- **Zero external Raku module dependencies** — includes a pure-Raku RFC 8259 JSON codec and uses `curl` for HTTPS transport.
- **Full REST API coverage** — auth checks, leads CRUD, contact channels, companies CRUD, search queries, and canonical bulk deletes.
- **Injectable HTTP transport** — pass a custom `transport` callback for deterministic offline unit tests.
- **Structured API errors** — catch `Autotouch::APIError` to inspect HTTP status codes and parsed error payloads.

## Installation

```bash
zef install Autotouch
```

## Authentication

Generate a scoped Developer API Key in [Autotouch](https://app.autotouch.ai) (**Settings -> Developer API Keys**). See the [Autotouch REST API documentation](https://www.autotouch.ai/docs/api/quickstart) for required scopes (`leads:read`, `leads:write`, `companies:read`, `companies:write`).

```bash
export AUTOTOUCH_API_KEY="your-api-key"
```

```raku
use Autotouch;

my $client = Autotouch::Client.from-env;
my $auth   = $client.auth-check;
say $auth;
```

## Quickstart

### Leads

```raku
use Autotouch;

my $client = Autotouch::Client.from-env;

# Create a lead (POST /leads/)
my $lead = $client.create-lead({
    email      => 'alex@acme.com',
    first_name => 'Alex',
    last_name  => 'Rivera',
    title      => 'VP of Sales',
});

# Retrieve a lead (GET /leads/{id})
my $fetched = $client.get-lead($lead<id>);

# Update scalar lead fields (PATCH /leads/{id})
$client.update-lead($lead<id>, { title => 'SVP of Sales' });

# Append contact channels (POST /leads/{id}/contact-channels)
$client.add-contact-channels($lead<id>, { emails => ['alex.rivera@acme.com'] });

# Query leads (POST /leads/query)
my $results = $client.query-leads({ limit => 25 });

# Delete leads (POST /leads/delete)
$client.delete-leads([$lead<id>]);
```

### Companies

```raku
# Create a company (POST /companies/)
my $company = $client.create-company({
    name   => 'Acme Corp',
    domain => 'acme.com',
});

# Query companies (POST /companies/query)
my $companies = $client.query-companies({ limit => 25 });

# Delete companies (POST /companies/delete)
$client.delete-companies([$company<id>]);
```

## Testing

```bash
raku -Ilib t/01-basic.rakutest
```

## Links

- Website: https://www.autotouch.ai
- API Quickstart: https://www.autotouch.ai/docs/api/quickstart
- Source: https://github.com/Autotouch-AI/autotouch-raku

## License

MIT — see [LICENSE](LICENSE).
