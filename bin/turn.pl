#!/usr/bin/env perl
use strict;
use warnings;
use Fcntl ':flock';

my ($pid, $kind, $cwd) = @ARGV;
exit 0 unless $pid && $kind;
$cwd ||= '/';
my $home = $ENV{FLOW_HOME} || ($ENV{HOME} || '') . '/.claude/sin-flow';
my $turn = "$home/gate.turn";
my $slots = number('FLOW_TURN_SLOTS', 2);
my $longest = number('FLOW_TURN_WAIT', 1800);
my $idle = number('FLOW_TURN_IDLE', 120);
my $related;
exit 0 unless $slots;
$ENV{PATH} = ($ENV{PATH} || '/usr/bin:/bin') . ':/usr/sbin:/sbin';

sub number {
  my ($name, $default) = @_;
  my $value = $ENV{$name};
  return defined $value && $value =~ /^\d+$/ ? $value : $default;
}

sub clean { my $text = shift; $text =~ s/[\t\r\n]+/ /g; return $text }

sub repo_of {
  my $dir = shift;
  while ($dir =~ m{^/.+}) {
    if (-d "$dir/.git") { last }
    if (open(my $link, '<', "$dir/.git")) {
      my $line = <$link> || '';
      return clean($1) if $line =~ m{^gitdir: .*?([^/]+)/\.git/worktrees/};
      last;
    }
    $dir =~ s{/[^/]*$}{};
  }
  $dir = $cwd unless $dir =~ m{^/.+};
  return clean($dir =~ m{([^/]+)/*$} ? $1 : '/');
}

sub alive { return kill(0, $pid) || $!{EPERM} }

sub processes {
  my %all;
  open(my $list, '-|', 'ps -axo pid=,ppid=,rss=,time=,stat= 2>/dev/null') or return \%all;
  while (<$list>) {
    my ($id, $parent, $rss, $time, $stat) = split;
    next unless defined $stat;
    my $days = $time =~ s/^(\d+)-// ? $1 : 0;
    my $cpu = 0;
    $cpu = $cpu * 60 + $_ for split /:/, $time;
    $all{$id} = { parent => $parent, rss => $rss, cpu => $cpu + $days * 86400, stat => $stat };
  }
  close $list;
  return \%all;
}

sub memory_of {
  my ($id, $rss) = @_;
  return $rss unless $^O eq 'darwin';
  local $SIG{SYS} = 'IGNORE';
  my $usage = "\0" x 512;
  my $footprint = eval { syscall(336, 9, $id + 0, 4, 0, $usage, 0) == 0 ? (unpack 'x16 Q8', $usage)[7] / 1024 : 0 };
  return $footprint || $rss;
}

sub tree_of {
  my ($all, $top) = @_;
  my %children;
  push @{ $children{ $all->{$_}{parent} } }, $_ for keys %$all;
  my @found = ($top);
  for (my $at = 0; $at < @found; $at++) { push @found, grep { $_ != $$ } @{ $children{ $found[$at] } || [] } }
  return @found;
}

sub pressed {
  if (open(my $info, '<', '/proc/meminfo')) {
    my %size = map { /^(\w+):\s+(\d+)/ ? ($1 => $2) : () } <$info>;
    return $size{MemTotal} && defined $size{MemAvailable} && $size{MemAvailable} < $size{MemTotal} / 10;
  }
  my $level = `sysctl -n kern.memorystatus_vm_pressure_level 2>/dev/null` || 0;
  return $level =~ /^(\d+)/ && $1 >= 2;
}

sub take {
  my (@free, @busy);
  open(my $door, '>>', "$turn.door") or return;
  return { busy => [] } unless flock($door, LOCK_EX | LOCK_NB);
  for my $slot (1 .. $slots) {
    open(my $lock, '+>>', $slot == 1 ? $turn : "$turn.$slot") or return;
    if (flock($lock, LOCK_EX | LOCK_NB)) { push @free, [$slot, $lock]; next }
    seek($lock, 0, 0);
    my ($holder, $what) = split /\t/, <$lock> || '';
    push @busy, { pid => $holder || 0, what => $what || 'heavy command' };
  }
  return { shared => 1 } if @busy && !$related && shares(@busy);
  $related = 1;
  return { busy => \@busy } if !@free || (@busy && @busy >= (pressed() ? 1 : $slots));
  my ($slot, $lock) = @{ $free[0] };
  truncate($lock, 0);
  syswrite($lock, "$pid\t$kind of " . repo_of($cwd) . "\t");
  return { slot => $slot, lock => $lock };
}

sub shares {
  my %holder = map { $_->{pid} => 1 } @_;
  my ($all, $at) = (processes(), $pid);
  for (1 .. 100) {
    return 1 if $holder{$at};
    return 0 unless $all->{$at} && $all->{$at}{parent} > 1;
    $at = $all->{$at}{parent};
  }
  return 0;
}

mkdir $home unless -d $home;
my $asked = time;
my ($held, $told);
while (1) {
  $held = take() or exit 0;
  exit 0 if $held->{shared};
  last if $held->{slot};
  if (!$told && @{ $held->{busy} } && time - $asked >= 1) {
    my ($first) = @{ $held->{busy} };
    print STDERR "sin-flow: this $kind waits for its turn, a $first->{what} runs" . ($first->{pid} ? " (pid $first->{pid})" : '') . ". It starts after $longest s at the latest.\n";
    $told = 1;
  }
  last if time - $asked >= $longest;
  select(undef, undef, undef, @{ $held->{busy} } ? 0.5 : 0.05);
  exit 0 unless alive();
}
my $waited = time - $asked;

my $child = fork;
exit 0 if !defined $child || $child;
setpgrp;
open(STDIN, '<', '/dev/null');
open(STDOUT, '>', '/dev/null');
open(STDERR, '>', '/dev/null');

my ($start, $peak, $samples, $next) = (time, 0, 0, 0);
my ($window, $used, $last, %before) = ($start, 0, $start);
while (alive()) {
  my $now = time;
  ($window, $used) = ($now, 0) if $now - $last > 15;
  $last = $now;
  if ($now >= $next) {
    my $all = processes();
    last if %$all && (!$all->{$pid} || $all->{$pid}{stat} =~ /^Z/);
    my ($memory, %cpu) = (0);
    for my $id (grep { $all->{$_} } tree_of($all, $pid)) {
      $memory += memory_of($id, $all->{$id}{rss});
      $cpu{$id} = $all->{$id}{cpu};
      my $more = $cpu{$id} - ($before{$id} || 0);
      $used += $more if $more > 0;
    }
    %before = %cpu;
    $peak = $memory if $memory > $peak;
    $next = $now + ($samples++ < 3 ? 1 : 3);
    if ($held->{slot} && %$all && $now - $window >= $idle) {
      last if $used < $idle / 20;
      ($window, $used) = ($now, 0);
    }
  }
  select(undef, undef, undef, 0.2);
}
truncate($held->{lock}, 0) if $held->{lock};

sub stamp { my @at = gmtime shift; return sprintf '%04d-%02d-%02dT%02d:%02d:%02dZ', $at[5] + 1900, $at[4] + 1, @at[3, 2, 1, 0] }

if (open(my $log, '>>', "$home/turn.log")) {
  my $head = -s $log ? '' : "start\tend\twaited_s\trepo\tkind\tpeak_mb\tslot\tpid\n";
  syswrite($log, $head . join("\t", stamp($start), stamp(time), $waited, repo_of($cwd), $kind, int($peak / 1024), $held->{slot} || 0, $pid) . "\n");
}
