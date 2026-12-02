#!/usr/bin/env perl
use strict;
use warnings;
use Errno qw(EEXIST EINTR);
use Fcntl qw(O_CREAT O_EXCL O_WRONLY);
use FindBin;
use JSON::PP qw(decode_json);
use Getopt::Long qw(GetOptions);
use IO::Select;
use IO::Socket::INET;
use Socket qw(inet_ntoa);
use Sys::Hostname qw(hostname);
use Time::HiRes qw(time);

# The packaged script finds the contract beside itself. The source tree
# keeps it alongside the diagnostic documentation and reference tests.
my $manifest = "$FindBin::Bin/fixture.json";
$manifest = "$FindBin::Bin/../diagnostics/gopher/fixture.json" unless -f $manifest;
open my $contract, '<:raw', $manifest or die "Cannot open $manifest: $!";
my $fixture = do { local $/; decode_json(<$contract>) };
close $contract;
die "Unsupported Gopher fixture schema\n" unless $fixture->{schema_version} == 1;

my $bind = '0.0.0.0';
my $port = 7070;
my $help;
my $usage = "Usage: perl gopher_diag_fixture.pl [--bind PC_IPV4] [--port PORT]\n";
GetOptions('bind=s' => \$bind, 'port=i' => \$port, 'help' => \$help) or die $usage;
if ($help) { print $usage; exit 0; }
die $usage if @ARGV || $port < 0 || $port > 65535;

my $listener = IO::Socket::INET->new(
    LocalAddr => $bind, LocalPort => $port, Proto => 'tcp', Listen => 16,
) or die "Cannot listen on ${bind}:$port ($!). Run without --bind to use all local IPv4 adapters.\n";
$| = 1;
$SIG{PIPE} = 'IGNORE' unless $^O eq 'MSWin32';
$port = $listener->sockport;
print "Gopher fixture listening on ${bind}:$port. Leave this window open. Ctrl+C stops it.\n";
print "Gopher fixture version $fixture->{fixture_version}\n";
show_config($bind, $port);

my $readable = IO::Select->new($listener);
my %clients;
while (1) {
    # Always monitor the listener, even while another client waits for a burst or EOF.
    my $now = time;
    for my $id (keys %clients) {
        my $client = $clients{$id};
        next if $client->{due} > $now;
        if ($client->{phase} eq 'send') {
            write_reply($id);
            next;
        }
        close_client($id);
    }
    my $next;
    for my $client (values %clients) {
        $next = $client->{due} if !defined($next) || $client->{due} < $next;
    }
    my $wait = defined($next) ? $next - time() : undef;
    $wait = 0 if defined($wait) && $wait < 0;
    for my $socket ($readable->can_read($wait)) {
        if ($socket == $listener) {
            my $peer = $listener->accept or next;
            binmode $peer, ':raw' or die "Cannot set raw socket mode: $!";
            $readable->add($peer);
            $clients{fileno($peer)} = {
                socket => $peer, phase => 'read', due => time() + 5, selector => '',
            };
            next;
        }
        my $id = fileno($socket);
        my $client = $clients{$id};
        my $size = sysread($socket, my $chunk, 258 - length($client->{selector}));
        next if !defined($size) && $! == EINTR;
        unless (defined($size) && $size) { close_client($id); next; }
        $client->{selector} .= $chunk;
        $client->{due} = time() + 5;
        my $end = index($client->{selector}, "\n");
        next if $end < 0 && length($client->{selector}) < 258;
        my $selector = $end < 0 ? $client->{selector} : substr($client->{selector}, 0, $end + 1);
        (my $display = $selector) =~ s/([^\x20-\x7e])/sprintf '\\x%02X', ord $1/ge;
        print $socket->peerhost, " selector [$display]\n";
        unless ($selector =~ s/\r\n\z// && exists $fixture->{routes}{$selector}) {
            print "Unknown or malformed selector, 0 response bytes\n";
            close_client($id);
            next;
        }
        $readable->remove($socket);
        my $route = $fixture->{routes}{$selector};
        my $body = $fixture->{bodies}{$route->{body}}{ascii};
        if ($route->{body} eq 'lab') {
            my ($ip, $local_port) = ($socket->sockhost, $socket->sockport);
            $body =~ s/\{ip\}/$ip/g;
            $body =~ s/\{port\}/$local_port/g;
        }
        $client->{body} = $body;
        $client->{route} = $route;
        $client->{phase} = 'send';
        $client->{due} = time() + $route->{initial_delay_ms} / 1000;
        write_reply($id) unless $route->{initial_delay_ms};

    }
}

sub write_reply {
    my ($id) = @_;
    my $client = $clients{$id};
    my $route = $client->{route};
    my $first = $route->{first_bytes};
    my $bytes = $first && !$client->{split} ? substr($client->{body}, 0, $first) : $client->{body};
    unless (send_all($client->{socket}, $bytes)) { close_client($id); return; }
    if ($first && !$client->{split}) {
        $client->{split} = 1;
        $client->{body} = substr($client->{body}, $first);
        $client->{due} = time() + $route->{gap_ms} / 1000;
    } elsif ($route->{close_delay_ms}) {
        $client->{phase} = 'close';
        $client->{due} = time() + $route->{close_delay_ms} / 1000;
    } else {
        close_client($id);
    }
}

sub close_client {
    my ($id) = @_;
    my $socket = delete($clients{$id})->{socket};
    $readable->remove($socket);
    close $socket;
}

sub send_all {
    my ($socket, $bytes) = @_;
    my $offset = 0;
    while ($offset < length($bytes)) {
        my $count = syswrite($socket, $bytes, length($bytes) - $offset, $offset);
        next if !defined($count) && $! == EINTR;
        return 0 unless defined($count) && $count;
        $offset += $count;
    }
    return 1;
}

sub show_config {
    my ($address, $port) = @_;
    if ($address eq '0.0.0.0') {
        # A UDP connect selects a local route without sending any application data.
        my $route = IO::Socket::INET->new(Proto => 'udp', PeerAddr => '192.0.2.1', PeerPort => 9);
        my (undef, undef, undef, undef, @packed) = gethostbyname(hostname());
        my %seen;
        my @addresses = grep { defined && !/^(?:127\.|0\.0\.0\.0$)/ && !$seen{$_}++ }
            ($route ? $route->sockhost : undef, map { inet_ntoa($_) } @packed);
        unless (@addresses == 1) {
            if (@addresses) {
                print "Choose the PC adapter on the X16's network. Put its line into FIXTURE.CFG:\n";
                print "\@$_:$port\n" for @addresses;
            } else {
                print "Run ipconfig. Put \@ followed by the PC's Wi-Fi or Ethernet IPv4 address,\n";
                print "then :$port on one line in FIXTURE.CFG.\n";
            }
            return;
        }
        $address = $addresses[0];
    }
    my $line = "\@${address}:$port";
    print "X16 FIXTURE.CFG line (use the PC adapter on the X16's LAN):\n$line\n";
    my $path = 'FIXTURE.CFG';
    if (sysopen(my $cfg, $path, O_WRONLY | O_CREAT | O_EXCL)) {
        binmode $cfg, ':raw' or die "Cannot set raw mode for $path: $!";
        print {$cfg} "$line\r\n" or die "Cannot write $path: $!";
        close $cfg or die "Cannot finish $path: $!";
        print "Created $path in the current folder. Use the endpoint shown above in your diagnostic.\n";
    } elsif ($! == EEXIST) {
        print "$path already exists locally. Check that it contains the line above before copying.\n";
    } else {
        warn "Could not create $path ($!). Enter the endpoint shown above in your diagnostic.\n";
    }
}
