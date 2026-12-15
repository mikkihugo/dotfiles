# Apply VTCode defaults without formatting the rest of the user's TOML.
use strict;
use warnings;
use JSON::PP qw(decode_json);

my ($fragment, @paths) = @ARGV;
open(my $config, '<:raw', $fragment) or die "could not read $fragment: $!\n";
my $defaults = do { local $/; decode_json(<$config>) };
close $config;
my $gateway_url = $defaults->{gatewayUrl};
for my $path (@paths) {
    next unless -e $path;
    if (!open(my $input, '<', $path)) {
        warn "WARNING: could not read $path: $!\n";
        next;
    } else {
        local $/;
        my $before = <$input> // '';
        close $input;
        my $text = $before;
        for my $field (qw(provider api_key_env default_model)) {
            my $value = $defaults->{agent}{$field};
            if (!( $text =~ s/^(\[agent\](?:(?!\n\[).)*?^\Q$field\E\s*=\s*)[^\n]+/${1}"$value"/ms )) {
                $text =~ s/^(\[agent\]\s*\n)/${1}$field = "$value"\n/m;
            }
        }
        $text =~ s/^custom_providers\s*=\s*\[[^\]]*\]/custom_providers = []/m;
        if ($text =~ /^\[mcp\]/m) {
            $text =~ s/^(\[mcp\](?:(?!\n\[).)*?^enabled\s*=\s*)(true|false)/${1}true/ms;
        } else {
            $text .= "\n[mcp]\nenabled = true\n";
        }
        $text =~ s/\[\[mcp\.providers\]\]\s*\nname\s*=\s*"centralcloud-mcp-gateway"\s*\n(?:(?!\[\[).)*?(?=\n\[\[|\Z)//msg;
        if ($text =~ /name = "ccgw"/) {
            $text =~ s/(\[\[mcp\.providers\]\]\s*\nname\s*=\s*"ccgw"\s*\n(?:(?!\[\[).)*?^endpoint\s*=\s*)"[^"]*"/${1}"$gateway_url"/ms;
        } else {
            $text .= $defaults->{mcpProvider};
        }
        if ($before ne $text) {
            # Mirror the existing behavior for user-managed links.
            open(my $output, '>', $path) or die "could not write $path: $!\n";
            print {$output} $text or die "could not write $path: $!\n";
            close $output or die "could not close $path: $!\n";
        }
        print "vtcode: normalized provider+mcp in $path\n";
    }
}
