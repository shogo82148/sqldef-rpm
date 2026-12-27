#!/usr/bin/env perl

use v5.44;
use utf8;
use strict;
use FindBin;
use POSIX qw(strftime locale_h);
use Actions::Core;

sub slurp($file) {
    open my $fh, "<", $file or die "failed to open $file: $!";
    local $/ = undef;
    my $content = <$fh>;
    close $fh;
    return $content;
}

sub spew($file, $content) {
    open my $fh, ">", "$file.tmp$$" or die "failed to open $file: $!";
    print $fh $content;
    close $fh or die "failed to close $file: $!";

    # rename replaces the original file, so carry over its permissions (e.g. the executable bit)
    if (my @stat = stat $file) {
        chmod $stat[2] & 07777, "$file.tmp$$" or die "failed to chmod $file.tmp$$: $!";
    }
    rename "$file.tmp$$", $file or die "failed to rename $file.tmp$$ to $file: $!";
}

my $build_sh = slurp("$FindBin::Bin/build.sh");
$build_sh =~ /VERSION=(\d+\.\d+\.\d+)/ or die "failed to parse VERSION from build.sh";
my $current_version = $1;
say STDERR "current version: $current_version";

my $release = `gh release view --repo sqldef/sqldef --template '{{ .name }} {{ .publishedAt }}' --json name,publishedAt`;
$release =~ /\Av?(\d+\.\d+\.\d+) (\d{4})-(\d{2})-(\d{2})T/ or die "failed to parse the latest release: $release";
my ($latest_version, $year, $month, $day) = ($1, $2, $3, $4);
say STDERR "latest version: $latest_version";
set_output('latest-version', $latest_version);

if ($current_version eq $latest_version) {
    say STDERR "already up-to-date";
    exit 0;
}

say STDERR "updating to $latest_version...";

# update build.sh
$build_sh =~ s/VERSION=\d+\.\d+\.\d+/VERSION=$latest_version/;
spew("$FindBin::Bin/build.sh", $build_sh);

# update sqldef.spec
my $spec = slurp("$FindBin::Bin/../rpmbuild/SPECS/sqldef.spec");
$spec =~ s/Version:\s+\d+\.\d+\.\d+/Version: $latest_version/;
$spec =~ s/Release:\s+\d+/Release: 1/;
setlocale(LC_TIME, "C");
# use the release date instead of today, so that the same version always generates the same changes.
# otherwise actions-commit-and-create-pr can't detect duplicated pull requests.
my $date = strftime "%a %b %d %Y", 0, 0, 0, $day, $month - 1, $year - 1900;
my $changelog = <<"END";
%changelog
* $date ICHINOSE Shogo <shogo82148\@gmail.com> - ${latest_version}-1
- bump v${latest_version}
END
$spec =~ s/%changelog/$changelog/;
spew("$FindBin::Bin/../rpmbuild/SPECS/sqldef.spec", $spec);
