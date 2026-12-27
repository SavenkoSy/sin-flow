#!/usr/bin/env perl
use strict;
use warnings;

my %code = map { $_ => 1 } qw(ts tsx js jsx mjs cjs mts cts rb py go java kt);
my %hash_comment = map { $_ => 1 } qw(rb py);
my %script = map { $_ => 1 } qw(ts tsx js jsx mjs cjs mts cts);
my @rank = qw(none logic visible);

my $syntax = join '|', qw(as in of is instanceof typeof keyof new return else if for while do switch case default const let var
  function async await yield throw try catch finally import export from type interface enum class extends implements readonly
  public private protected static get set abstract declare namespace satisfies infer asserts delete void break continue
  def end and or not unless elsif then begin rescue ensure next lambda with pass raise elif assert);
my $statement = qr/^(?:return|await|throw|yield|import|export|const|let|var|async|break|continue|else|typeof|if|end|begin|do|then|next|private|public|protected)\b/;
my $style_name = qr/(?<![\w.])(?:className|classNames?|classList|class|styles?|sx|css|tw|cn|clsx|cva|twMerge|styled|keyframes)(?=\s*(?:[=:.(\[]|""))|\w(?:ClassName|Class|Styles?)\s*[=:]|\.(?:classList|style)\b/;
my $style_key = qr/(?:^|[{,(\s])(?:color|background\w*|border\w*|padding\w*|margin\w*|font\w*|lineHeight|letterSpacing|text(?:Align|Decoration|Transform|Overflow)|width|height|(?:min|max)(?:Width|Height)|opacity|zIndex|display|gap|rowGap|columnGap|flex\w*|grid\w*|boxShadow|transform|transition\w*|animation\w*|overflow\w*)\s*:/;
my $markup = qr{</|/>|<>|(?<![\w\$.)\]<])<[A-Za-z]|^>$};
my $text_call = qr/(?<![\w.])(?:t|\$t|i18n\.t|I18n\.t|translate|formatMessage)\(|\b(?:innerHTML|innerText|textContent|dangerouslySetInnerHTML|createElement|setAttribute)\b/;
my $ruby_markup = qr/(?<![\w.])(?:content_tag|link_to|button_to|image_tag|render|raw|safe_join)\b|(?<!\w)tag\.|\.html_safe/;
my $class_word = qr/^(?:hidden|block|inline|flex|grid|absolute|relative|sticky|truncate|uppercase)$|^-?[a-z]+(?:-[a-z]+)*-(?:\d[\w.\/]*|\[.+\]|xs|sm|md|lg|xl|full|auto|none)$|^#[0-9a-fA-F]{3,8}$|^-?[\d.]+(?:px|rem|em|%|vh|vw)$/;
my $asset = qr/\.(?:css|scss|sass|less|svg|png|jpe?g|gif|webp|avif|woff2?)$/;

open my $list, '<', $ARGV[0] or die "look.pl: no list of screen files\n";
my (@screens, %wanted);
while (<$list>) { chomp; push @screens, $_; $wanted{$_} = 1 }
close $list;

my (%class, %why, %seen, $path, $kind, %open, %import, @statements);

sub bump {
  my ($level, $reason) = @_;
  return if ($class{$path} // 0) >= $level;
  $class{$path} = $level;
  $reason =~ s/^\s+|\s+$//g;
  $reason =~ s/\s+/ /g;
  $why{$path} = substr $reason, 0, 120;
}

sub lex {
  my ($side, $rest) = @_;
  my ($out, @strings) = ('');
  while (length $rest) {
    if ($open{$side}) {
      last unless $rest =~ s{^.*?\*/}{};
      $open{$side} = 0;
      next;
    }
    if ($rest =~ s{^/\*}{}) { $open{$side} = 1; next }
    last if $rest =~ m{^//} && $out !~ /:$/ && $script{$kind};
    last if $rest =~ /^#(?!\{)/ && $hash_comment{$kind};
    if ($rest =~ /^(["'`])/ && ($1 eq '`' || $out !~ /\w$/)) {
      my $quote = $1;
      if ($rest =~ s/^$quote((?:\\.|[^\\$quote])*)$quote//) {
        push @strings, [$out, $1];
        $out .= '""';
        next;
      }
      if ($quote eq '`') {
        push @strings, [$out, substr $rest, 1];
        $out .= '""';
        last;
      }
    }
    $rest =~ s/^(.)//s;
    $out .= $1;
  }
  $out =~ s/^\s+|\s+$//g;
  return ($out, @strings);
}

sub shown_string {
  my ($before, $text) = @{$_[0]};
  return 0 if $before =~ /(?:[=!]==?|\bcase|\bfrom|\bimport|\brequire(?:_relative)?|\bimport\(|\brequire\()\s*$/;
  return 0 if $text =~ /^use (?:client|server|cache)$/;
  $text =~ s/[\$#]\{[^}]*\}//g;
  return 1 if $text =~ $class_word || $text =~ /[\x80-\xff]/;
  return 0 unless $text =~ /[A-Za-z]/;
  return $text =~ /\s/ || $text =~ /^[A-Z][a-z]/;
}

sub prose {
  my ($text) = @_;
  1 while $text =~ s/\{[^{}]*\}/ /g;
  $text =~ s/^\s+|\s+$//g;
  return 1 if $text =~ /[\x80-\xff]/;
  while ($text =~ /(?<![\w.\$-])([A-Za-z][A-Za-z']*)(?= ([A-Za-z][A-Za-z']*)(?!\w))/g) {
    my ($one, $two) = ($1, $2);
    return 1 unless $one =~ /^(?:$syntax)$/ || $two =~ /^(?:$syntax)$/;
  }
  return 0 if $text =~ $statement || $text !~ /[A-Za-z]/ || $text !~ /^[A-Za-z0-9 .,!'-]+$/;
  return 0 if $text =~ /^(?:[\w.]+,\s*)+$/ || $text =~ /^\w+(?:\.\w+)+$/ || $text =~ / - /;
  return 1;
}

sub judge {
  my ($raw, $code, @strings) = @_;
  return if $raw !~ /\S/;
  return bump(1, $raw) if $code eq '' || $code eq '{}';
  return bump(1, $raw) if $code =~ /^(?:console|logger|log|Rails\.logger)\.\w+/ && $code !~ /;\s*\S/;
  return bump(2, $raw) if $code =~ $markup || $code =~ $style_name || $code =~ $style_key || $code =~ $text_call;
  return bump(2, $raw) if $kind eq 'rb' && $code =~ $ruby_markup;
  return bump(2, $raw) if $script{$kind} && $code =~ /^[A-Za-z][\w:-]*=(?:\{|"")/ && $code !~ /^(?:on[A-Z]\w*|key|ref|data-[\w-]+)=/;
  return bump(2, $raw) if $script{$kind} && $code =~ /^\{[^\s}]/;
  return bump(2, $raw) if grep { shown_string($_) } @strings;
  return bump(2, $raw) if prose($code);
  bump(1, $raw);
}

sub close_import {
  my ($side) = @_;
  my $found = delete $import{$side};
  push @statements, { %$found, side => $side } if $found && $found->{changed};
}

sub import_line {
  my ($side, $changed, $line) = @_;
  my $now = $import{$side};
  if (!$now) {
    my $starts = $script{$kind}
      ? $line =~ /^\s*import(?:\s+(?!\()|\{|["'])|^\s*export\s+(?:type\s+)?(?:\{|\*)|^\}\s*from\s*["']|^\s*(?:const|let|var)\s+[\w\$\s{},:]+=\s*require\(\s*["'][^"']+["']\s*\);?\s*$/
      : $kind eq 'rb' ? $line =~ /^\s*require(?:_relative)?\s+["']/
      : $kind eq 'py' ? $line =~ /^\s*(?:from\s+[\w.]+\s+import\b|import\s+\w)/
      : 0;
    return 0 unless $starts;
    $now = $import{$side} = { text => '', changed => 0 };
  }
  $now->{text} .= "$line\n";
  $now->{changed} ||= $changed;
  my $text = $now->{text};
  my $ends = $script{$kind}
    ? $text =~ /\bfrom\s*["'][^"']+["']|^\s*import\s*["'][^"']+["']|\brequire\(/ || ($text =~ /^\s*export\b/ && $text =~ /\}\s*;?\s*$/ && $text !~ /\bfrom\s*$/)
    : $text !~ /\((?![^)]*\))/ && $text !~ /\\\s*$/;
  close_import($side) if $ends;
  return 1;
}

sub names_of {
  my ($text) = @_;
  return () if $text =~ /^\s*(?:import|export)\s+type\b/;
  my @names;
  if ($kind eq 'py') {
    (my $all = $text) =~ s/^\s*from\s+\S+\s+import|^\s*import|[()\\]//g;
    return grep { length } map { s/^\s+|\s+$//gr } split /,/, $all;
  }
  if ($text =~ s/\{(.*?)\}//s) {
    push @names, grep { length && !/^type\s/ } map { s/^\s+|\s+$//gr } split /,/, $1;
  }
  push @names, "* as $1" if $text =~ s/\*\s+as\s+([\w\$]+)//;
  push @names, $1 if $text =~ /^\s*(?:import|const|let|var)\s+([\w\$]+)/;
  return @names;
}

sub judge_imports {
  my %names = ('-' => {}, '+' => {});
  for my $one (@statements) {
    my $text = $one->{text};
    my ($source) = $text =~ /(?:\bfrom|\bimport|\brequire(?:_relative)?)\s*\(?\s*["']([^"']+)["']/;
    ($source) = $text =~ /(?:from|import)\s+([\w.]+)/ if !defined $source && $kind eq 'py';
    my @names = names_of($text);
    if (defined $source && $source =~ $asset) { bump(2, $text); next }
    next if $kind eq 'rb' || $text =~ /^\s*(?:import|export)\s+type\b/ || ($text =~ /\{/ && !@names);
    if (!defined $source) { bump(1, $text); next }
    if ($source =~ m{(?:^|[/.])components?(?:[/.]|$)}i) { bump(2, $text); next }
    if (!@names && $text !~ /^\}/) { bump(1, $text); next }
    $names{$one->{side}}{$_} = $source for @names;
  }
  my @old = sort keys %{$names{'-'}};
  my @new = sort keys %{$names{'+'}};
  return unless @old && @new;
  return bump(1, "import @new") if "@old" ne "@new";
  for my $name (@new) {
    bump(1, "import $name from $names{'+'}{$name}") if $name =~ /^[A-Z]\w*[a-z]/ && $names{'-'}{$name} ne $names{'+'}{$name};
  }
}

sub close_hunk {
  for my $side ('-', '+') {
    next unless $import{$side};
    bump(1, $import{$side}{text}) if $import{$side}{changed};
    delete $import{$side};
  }
  %open = ();
}

sub close_file {
  return unless defined $path;
  close_hunk();
  judge_imports();
  @statements = ();
}

my ($old_left, $new_left) = (0, 0);
while (my $line = <STDIN>) {
  $line =~ s/\r?\n$//;
  if ($old_left <= 0 && $new_left <= 0) {
    if ($line =~ m{^diff --git .* b/(.*)$}) {
      close_file();
      $path = $wanted{$1} ? $1 : undef;
      next unless defined $path;
      $seen{$path} = 1;
      ($kind) = $path =~ /\.([A-Za-z0-9]+)$/;
      $kind = lc($kind // '');
      next;
    }
    if ($line =~ /^@@ -\d+(?:,(\d+))? \+\d+(?:,(\d+))? @@/) {
      ($old_left, $new_left) = ($1 // 1, $2 // 1);
      close_hunk() if defined $path;
      next;
    }
    bump(2, $line) if defined $path && $line =~ /^(?:rename from|Binary files|GIT binary patch)/;
    next;
  }
  my $mark = substr $line, 0, 1;
  next if $mark eq '\\';
  $old_left-- if $mark ne '+';
  $new_left-- if $mark ne '-';
  next unless defined $path;
  my $text = length $line ? substr $line, 1 : '';
  my $changed = $mark eq '-' || $mark eq '+';
  if (!$code{$kind}) {
    bump(2, $text) if $changed;
    next;
  }
  for my $side ($changed ? $mark : ('-', '+')) {
    next if !$open{$side} && import_line($side, $changed, $text);
    my ($code, @strings) = lex($side, $text);
    judge($text, $code, @strings) if $changed;
  }
}
close_file();

for my $screen (@screens) {
  $path = $screen;
  bump(2, 'the diff does not show this file') unless $seen{$screen};
  print join("\t", $rank[$class{$screen} // 0], $screen, $why{$screen} // '-'), "\n";
}
