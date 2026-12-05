#!/usr/bin/perl
# Stops the RuneScape: Dragonwilds server crashing when a 9th player joins.
#
# The game hands every player a colour from a fixed pool. When every colour is taken, its lookup
# (called from ADominionGameStateBase::AddPlayerState) returns nullptr and
# ADominionPlayerState::SetPlayerColor reads through it: SIGSEGV, the whole server goes down.
# Measured on build hotfix-CL-261625 with MaxPlayers=12: five crashes, each seconds after the 9th
# player state appeared; 8 players ran fine.
#
# The patch changes 6 bytes in that lookup: when no colour is free it returns the first colour of
# the pool instead of nullptr. The extra player shares a colour with another; the pool itself is
# not touched (nothing is claimed, so nothing is released twice).
#
# Signature based, idempotent and fail-safe: if the exact bytes are not found once (a game update
# moved the code), the file is left alone and the server runs unpatched, as before.
# Usage: flux-colour-patch.pl <path to RSDragonwildsServer-Linux-Shipping>
use strict;
use warnings;

my $old  = pack('H*', '31f6' . '660f1f440000' . '837c3020ff740b4883c6284839f275f0' . 'eb2d');
my $new  = pack('H*', '31f6' . '31ff0f1f4000' . '837c3020ff740b4883c6284839f275f0' . 'eb3c');
# What the new jump (0x3c past its end) must land on: return pool[edi] without claiming it.
my $tail = pack('H*', '4863cf488d0c89488d04c8488903ebe8');

# Never fails the start: every outcome prints one line and exits 0.
my $path = shift or do { print "colour patch: no binary given, skipped\n"; exit 0 };
open(my $fh, '+<:raw', $path) or do { print "colour patch: cannot open $path, skipped\n"; exit 0 };
my $data = do { local $/; <$fh> };

sub count { my ($hay, $needle) = @_; my ($n, $i) = (0, -1); $n++ while (($i = index($hay, $needle, $i + 1)) >= 0); return $n; }

if (count($data, $new) == 1 && count($data, $old) == 0) { print "colour patch: already applied\n"; exit 0; }
if (count($data, $old) != 1) { print "colour patch: signature not found (game build changed?), left untouched\n"; exit 0; }
my $at = index($data, $old);
if (substr($data, $at + length($old) + 0x3c, length($tail)) ne $tail) { print "colour patch: jump target differs, left untouched\n"; exit 0; }

unless (seek($fh, $at, 0) && print($fh $new) && close($fh)) { print "colour patch: write failed ($!), left as it was\n"; exit 0; }
printf "colour patch: applied at offset 0x%x (9th+ player shares a colour instead of crashing the server)\n", $at;
