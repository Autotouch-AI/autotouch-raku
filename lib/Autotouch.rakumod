unit module Autotouch:ver<0.1.0>:auth<zef:autotouch>:api<1>;

constant DEFAULT-BASE-URL = 'https://app.autotouch.ai/api';
constant SDK-VERSION      = '0.1.0';
constant USER-AGENT       = 'autotouch-raku/' ~ SDK-VERSION;

class APIError is Exception is export {
    has Int $.status is required;
    has Str $.body = '';
    has $.payload = Nil;
    has Str $.detail = '';

    method message(--> Str) {
        my $msg = $!detail;
        if !$msg && $!payload ~~ Associative {
            for <detail message error> -> $k {
                if $!payload{$k}:exists && $!payload{$k}.defined {
                    $msg = $!payload{$k}.Str;
                    last;
                }
            }
        }
        $msg ?? "Autotouch API error (HTTP $!status): $msg"
             !! "Autotouch API error (HTTP $!status)";
    }
}

module JSON {
    sub escape-str(Str:D $s --> Str) {
        my $out = $s;
        $out ~~ s:g/ "\\" /\\\\/;
        $out ~~ s:g/ "\"" /\\"/;
        $out ~~ s:g/ "\b" /\\b/;
        $out ~~ s:g/ "\f" /\\f/;
        $out ~~ s:g/ "\n" /\\n/;
        $out ~~ s:g/ "\r" /\\r/;
        $out ~~ s:g/ "\t" /\\t/;
        '"' ~ $out ~ '"';
    }

    our sub encode($val --> Str) {
        return 'null' unless $val.defined;
        return $val ?? 'true' !! 'false' if $val ~~ Bool;
        return $val.Str if $val ~~ Int | Rat | Num;
        return escape-str($val) if $val ~~ Str;
        if $val ~~ Associative {
            my @pairs = $val.keys.sort.map({ escape-str(.Str) ~ ':' ~ encode($val{$_}) });
            return '{' ~ @pairs.join(',') ~ '}';
        }
        if $val ~~ Positional {
            my @items = $val.list.map({ encode($_) });
            return '[' ~ @items.join(',') ~ ']';
        }
        escape-str($val.Str);
    }

    grammar Parser {
        rule TOP     { ^ <value> $ }
        token ws     { <[ \x20 \x09 \x0A \x0D ]>* }
        rule value   { <object> | <array> | <string> | <number> | <true> | <false> | <null> }
        rule object  { '{' <pair> *% ',' '}' }
        rule pair    { <string> ':' <value> }
        rule array   { '[' <value> *% ',' ']' }
        token string { '"' $<chars>=( [ <-[ " \\ \x00..\x1F ]> | '\\' [ <[ " \\ / b f n r t ]> | 'u' <[ 0..9 a..f A..F ]> ** 4 ] ]* ) '"' }
        token number { '-'? [ '0' | <[ 1..9 ]> <[ 0..9 ]>* ] [ '.' <[ 0..9 ]>+ ]? [ <[ e E ]> <[ + - ]>? <[ 0..9 ]>+ ]? }
        token true   { 'true' }
        token false  { 'false' }
        token null   { 'null' }
    }

    class Actions {
        method TOP($/)    { make $<value>.made }
        method value($/)  { make ($<object> // $<array> // $<string> // $<number> // $<true> // $<false> // $<null>).made }
        method object($/) {
            my %h;
            for $<pair> -> $p {
                my ($k, $v) = $p.made;
                %h{$k} = $v;
            }
            make %h;
        }
        method pair($/)   { make ($<string>.made, $<value>.made) }
        method array($/)  { make [ $<value>.map(*.made) ] }
        method true($/)   { make True }
        method false($/)  { make False }
        method null($/)   { make Nil }
        method number($/) {
            my $s = ~$/;
            make ($s.contains('.') || $s.lc.contains('e')) ?? $s.Num !! $s.Int;
        }
        method string($/) {
            my $raw = ~$<chars>;
            my $unescaped = $raw.subst(
                / \\ ( <[ " \\ / b f n r t ]> | 'u' <[ 0..9 a..f A..F ]> ** 4 ) /,
                -> $m {
                    my $esc = ~$m[0];
                    if $esc.starts-with('u') {
                        :16($esc.substr(1)).chr;
                    } else {
                        given $esc {
                            when '"'  { '"' }
                            when '\\' { '\\' }
                            when '/'  { '/' }
                            when 'b'  { "\b" }
                            when 'f'  { "\f" }
                            when 'n'  { "\n" }
                            when 'r'  { "\r" }
                            when 't'  { "\t" }
                            default   { $esc }
                        }
                    }
                },
                :g
            );
            make $unescaped;
        }
    }

    our sub decode(Str:D $json) {
        my $m = Parser.parse($json, :actions(Actions.new));
        die "Invalid JSON payload" unless $m;
        $m.made;
    }
}

sub uri-escape(Str:D $segment --> Str) {
    $segment.encode('utf-8').list.map({
        my $c = .chr;
        ($c ~~ /<[ A..Z a..z 0..9 \- _ . ~ ]>/) ?? $c !! sprintf('%%%02X', $_);
    }).join;
}

class Client is export {
    has Str $.api-key is required;
    has Str $.base-url = DEFAULT-BASE-URL;
    has Int $.timeout  = 30;
    has Str $.user-agent = USER-AGENT;
    has &.transport;

    submethod TWEAK() {
        die "Autotouch API key must not be empty" unless $!api-key.trim.chars;
        $!base-url = $!base-url.trim.subst(/ '/' + $ /, '');
    }

    method from-env(:$base-url, Int :$timeout = 30, :&transport --> Client) {
        my $key = (%*ENV<AUTOTOUCH_API_KEY> // '').trim;
        die "AUTOTOUCH_API_KEY environment variable is required" unless $key.chars;
        my $url = ($base-url // %*ENV<AUTOTOUCH_BASE_URL> // DEFAULT-BASE-URL).Str;
        self.new(api-key => $key, base-url => $url, :$timeout, :&transport);
    }

    method request(Str:D $method, Str:D $path, :$body) {
        my $norm-path = $path.starts-with('/') ?? $path !! '/' ~ $path;
        my $url = $!base-url ~ $norm-path;

        my %headers = (
            'Authorization' => 'Bearer ' ~ $!api-key,
            'Accept'        => 'application/json',
            'User-Agent'    => $!user-agent,
        );
        my Str $encoded-body = '';
        if $body.defined {
            %headers<Content-Type> = 'application/json';
            $encoded-body = Autotouch::JSON::encode($body);
        }

        my %resp = &!transport.defined
            ?? &!transport($method, $url, %headers, $encoded-body)
            !! self!curl-request($method, $url, %headers, $encoded-body);

        my Int $status = (%resp<status> // 0).Int;
        my Str $resp-body = (%resp<body> // '').Str;

        my $parsed = Nil;
        if $resp-body.trim.chars {
            try {
                $parsed = Autotouch::JSON::decode($resp-body);
            }
        }

        if $status < 200 || $status >= 300 {
            APIError.new(:$status, body => $resp-body, payload => $parsed).throw;
        }

        $parsed;
    }

    method !curl-request(Str:D $method, Str:D $url, %headers, Str:D $body --> Hash) {
        my @cmd = 'curl', '--silent', '--show-error',
                  '--max-time', $!timeout.Str,
                  '-X', $method,
                  '--write-out', "\n" ~ '%{http_code}';
        for %headers.keys.sort -> $k {
            @cmd.push('-H', "$k: %headers{$k}");
        }
        if $body.chars {
            @cmd.push('--data-binary', '@-');
        }
        @cmd.push($url);

        my $proc = $body.chars
            ?? run(@cmd, :in, :out, :err)
            !! run(@cmd, :out, :err);
        if $body.chars {
            $proc.in.spurt($body, :close);
        }
        my $out = $proc.out.slurp(:close);
        my $err = $proc.err.slurp(:close);
        if $proc.exitcode != 0 {
            die "Autotouch HTTP transport failed: " ~ $err.trim;
        }

        my $idx = $out.rindex("\n");
        my $raw-body = $idx.defined ?? $out.substr(0, $idx) !! '';
        my $code-str = $idx.defined ?? $out.substr($idx + 1).trim !! $out.trim;
        { status => $code-str.Int, body => $raw-body };
    }

    # --- Auth ---
    method auth-check() {
        self.request('GET', '/auth/check');
    }

    # --- Leads ---
    method create-lead(%payload) {
        self.request('POST', '/leads/', body => %payload);
    }

    method get-lead(Str:D $lead-id) {
        die "lead-id must not be empty" unless $lead-id.trim.chars;
        self.request('GET', '/leads/' ~ uri-escape($lead-id.trim));
    }

    method update-lead(Str:D $lead-id, %payload) {
        die "lead-id must not be empty" unless $lead-id.trim.chars;
        self.request('PATCH', '/leads/' ~ uri-escape($lead-id.trim), body => %payload);
    }

    method add-contact-channels(Str:D $lead-id, %payload) {
        die "lead-id must not be empty" unless $lead-id.trim.chars;
        self.request('POST', '/leads/' ~ uri-escape($lead-id.trim) ~ '/contact-channels', body => %payload);
    }

    method query-leads(%query = {}) {
        self.request('POST', '/leads/query', body => %query);
    }

    method delete-leads(@lead-ids) {
        my @ids = @lead-ids.map(*.Str.trim).grep(*.chars);
        die "lead-ids must contain at least one ID" unless @ids.elems;
        self.request('POST', '/leads/delete', body => {
            selection => { mode => 'ids', ids => @ids }
        });
    }

    # --- Companies ---
    method create-company(%payload) {
        self.request('POST', '/companies/', body => %payload);
    }

    method get-company(Str:D $company-id) {
        die "company-id must not be empty" unless $company-id.trim.chars;
        self.request('GET', '/companies/' ~ uri-escape($company-id.trim));
    }

    method update-company(Str:D $company-id, %payload) {
        die "company-id must not be empty" unless $company-id.trim.chars;
        self.request('PATCH', '/companies/' ~ uri-escape($company-id.trim), body => %payload);
    }

    method query-companies(%query = {}) {
        self.request('POST', '/companies/query', body => %query);
    }

    method delete-companies(@company-ids) {
        my @ids = @company-ids.map(*.Str.trim).grep(*.chars);
        die "company-ids must contain at least one ID" unless @ids.elems;
        self.request('POST', '/companies/delete', body => {
            selection => { mode => 'ids', ids => @ids }
        });
    }
}
