use Object::Pad;

class Everything::PluginFactory;

use namespace::autoclean;
use Try::Tiny;
use Module::Runtime qw(use_module);

field $PLUGINCLASS :param :reader;
field $errors :reader = {};    # class => why it didn't compile
field $plugins :reader;        # name => class

sub BUILDARGS { my ($class, $plugin_class) = @_; return (PLUGINCLASS => $plugin_class) }

ADJUST { $plugins = $self->_build_plugins }

sub error_string
{
  my ($self) = @_;
  return unless $self->errors;

  my $string = "";

  foreach my $key (keys %{$self->errors})
  {
    $string .= "$key compilation failed: ".$self->errors->{$key}."\n";
  }

  return $string;
}

sub _build_plugins
{
  my ($self) = @_;

  my $plugins = {};

  my $modulepath = $self->PLUGINCLASS;
  $modulepath =~ s/::/\//g;
  foreach my $path (@INC)
  {
    if(-d "$path/$modulepath/")
    {
       my $dirhandle;
       opendir($dirhandle,"$path/$modulepath");
       foreach my $module(readdir($dirhandle))
       {
         my $fullmodule = "$path/$modulepath/$module";
         next unless -e $fullmodule and -f $fullmodule;
         my ($pluginname) = $module =~ /^([^\.]+)/;
         my $plugin_class = $self->PLUGINCLASS."::$pluginname";

         try {
           use_module($plugin_class);
           $plugins->{"$pluginname"} = $plugin_class;
         } catch {
           $self->errors->{"$plugin_class"} = $_;
         };
       }
       last;
    }
  }

  return $plugins;
}

sub available
{
  my ($self, $pluginname) = @_;

  return $self->plugins->{$pluginname};

}

sub all
{
  my ($self) = @_;
  return [keys %{$self->plugins}];
}

# { name => an object of its class }
sub instances
{
  my ($self) = @_;
  return { map { $_ => $self->plugins->{$_}->new } keys %{$self->plugins} };
}

1;
