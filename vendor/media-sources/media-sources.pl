#!/usr/bin/perl
# Runs media-sources.dylib inside the system's own perl. See main.m.
use strict;
use warnings;
use DynaLoader;

my $path = shift @ARGV or die "Usage: media-sources.pl <media-sources.dylib>\n";
my $library = DynaLoader::dl_load_file($path, 0) or die "Could not load $path: " . DynaLoader::dl_error() . "\n";
my $symbol = DynaLoader::dl_find_symbol($library, "media_sources_run") or die "media_sources_run not found\n";
DynaLoader::dl_install_xsub("main::media_sources_run", $symbol);
&main::media_sources_run();
