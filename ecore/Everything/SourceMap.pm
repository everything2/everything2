package Everything::SourceMap;

use strict;
use warnings;

use Everything::Globals;
use Everything::PureGates;

=head1 NAME

Everything::SourceMap - which files a node's page is made of

=head1 SYNOPSIS

  my $map = Everything::SourceMap->of($node);

=head1 DESCRIPTION

The Everything Developer nodelet lists them with links to GitHub:

  { githubRepo, branch, commitHash, components => [ { type, name, path, description } ] }

docs/spec/developer-sourcemap-system.md has the details.

=cut

sub of
{
  my ($class, $node) = @_;
  return {
    githubRepo => 'https://github.com/everything2/everything2',
    branch     => 'master',
    commitHash => $class->CONF->last_commit || 'master',
    components => [ $class->_components($node) ],
  };
}

sub _file
{
  my ($type, $name, $path, $description) = @_;
  return { type => $type, name => $name, path => $path, description => $description };
}

sub _components
{
  my ($class, $node) = @_;
  my $type = $node->type->title;
  return $class->_page($node)     if $node->isa('Everything::Node::superdoc');
  return $class->_nodelet($node)  if $type eq 'nodelet';
  return $class->_code_node($type, $node) if $type eq 'maintenance' || $type eq 'htmlcode';
  return;
}

sub _nodelet
{
  my ($class, $node) = @_;
  my $name = $class->_component_name($node);
  return (
    _file('react_component', $name, "react/components/Nodelets/$name.js", 'React component'),
    _file('test', "$name.test.js", "react/components/Nodelets/$name.test.js", 'Component tests'),
  );
}

# A page class or an entry in Everything::PureGates, and the React document it fills (a feed has none)
sub _page
{
  my ($class, $node) = @_;
  my $name = $node->page_name;

  if (exists Everything::PureGates->registry->{$name})
  {
    return (_file('page_class', 'PureGates', 'ecore/Everything/PureGates.pm', "Page entry ($name)"), $class->_document($node));
  }
  my $page = "Everything::Page::$name";
  return unless $page->can('new');
  return (_file('page_class', $name, "ecore/Everything/Page/$name.pm", 'Page class'), $page->can('buildReactData') ? $class->_document($node) : ());
}

# Some pages share a component, or have one with another name: the page registry says which
sub _document
{
  my ($class, $node) = @_;
  my $name = $class->_component_name($node);
  my $path = "react/components/Documents/$name.js";
  return _file('react_document', $name, $path, 'React document component') if -e $class->CONF->everything_root . "/$path";
  return _file('react_document', 'DocumentComponent', 'react/components/DocumentComponent.js',
    'The registry of React documents (' . $node->page_name . ')');
}

sub _code_node
{
  my ($class, $type, $node) = @_;
  return (
    _file('controller', "Everything::Controller::$type", "ecore/Everything/Controller/$type.pm", 'Controller class'),
    _file('react_component', 'SystemNode', 'react/components/Documents/SystemNode.js', 'Generic system node display component'),
    map { _file('database_table', $_, 'db/schema/deploy/baseline.sql', "Node type table: $_") } split /,/, $node->type->NODEDATA->{sqltable} || '',
  );
}

# "wheel of surprise" is WheelOfSurprise
sub _component_name
{
  my ($class, $node) = @_;
  return join '', map { ucfirst lc } split /\s+/, $node->title =~ s/[^\w\s]//gr;
}

1;
