{ config, lib, pkgs, ... }:
let
  dotfiles = "git+file://${config.home.homeDirectory}/dotfiles";
  appimageShims = pkgs.writeShellScriptBin "firefox" ''
    unset LD_LIBRARY_PATH GTK_PATH GTK_DATA_PREFIX GTK_EXE_PREFIX \
          GTK_IM_MODULE_FILE GDK_PIXBUF_MODULE_FILE GIO_MODULE_DIR APPDIR
    exec ${lib.getExe config.programs.firefox.finalPackage} "$@"
  '';

  appimage-run' = pkgs.appimage-run.override {
    extraPkgs = p: [
      p.libgpg-error
    ];
  };
in
{
  programs.nushell = {
    enable = true;
    loadSessionVariables = true;
    extraEnv = ''
    $env.PATH = ($env.PATH | prepend ($env.HOME | path join ".cargo" "bin"))
    $env.EDITOR = "hx"
    $env.PKMS_DIR = ($env.HOME | path join "Documents" "PKMS")
    $env.SOPS_AGE_KEY_CMD = "ssh-to-age -private-key -i /home/armand/.ssh/id_ed25519"

    '';
    extraConfig = ''
      const stf_completions = (
        if ($nu.home-dir | path join ".cache" "stf" "completions.nu" | path exists) {
          $nu.home-dir | path join ".cache" "stf" "completions.nu"
        } else {
          null
        }
      )
      
      source $stf_completions

      $env.config.buffer_editor = "hx"
      $env.config.show_banner = false
      $env.config.rm.always_trash = true
      $env.config.completions.case_sensitive = false
      $env.config.completions.quick = true
      $env.config.completions.partial = true
      $env.config.completions.algorithm = "fuzzy"
      $env.config.completions.external.enable = true
      $env.config.completions.external.max_results = 100

      # Define completers BEFORE referencing them
      let carapace_completer = {|spans: list<string>|
          carapace $spans.0 nushell ...$spans
          | from json
          | if ($in | default [] | where value == $"($spans | last)ERR" | is-empty) { $in } else { null }
      }

      $env.CARAPACE_BRIDGES = 'zsh,fish,bash,inshellisense'

      let zoxide_completer = {|spans|
          $spans | skip 1 | zoxide query -l ...$in | lines | where {|x| $x != $env.PWD}
      }

      let multiple_completers = {|place|
          let spans = $place.command
          # alias fixer start
          let expanded_alias = scope aliases
          | where name == $spans.0
          | get -o 0.expansion

          let spans = if $expanded_alias != null {
            $spans
            | skip 1
            | prepend ($expanded_alias | split row ' ' | take 1)
          } else {
            $spans
          }
          # alias fixer end

          match $spans.0 {
            stf => null
            __zoxide_z | __zoxide_zi => (do $zoxide_completer $spans)
            _ => (do $carapace_completer $spans)
          }
      }

      # NOW set the completer to use the variable
      $env.config.completions.external.completer = $multiple_completers

      def --env y [...args: string] {
        if ("ZELLIJ" in $env) {
          if (which foot | is-not-empty) {
            job spawn { ^foot -e yazi ...$args }
          } else {
            job spawn { ^ghostty -e yazi ...$args }
          }
        } else {
          let tmp = (mktemp -t "yazi-cwd.XXXXX")
          ^yazi ...$args --cwd-file $tmp
          let cwd = (open $tmp | str trim)
          if $cwd != "" and $cwd != $env.PWD {
            cd $cwd
          }
          rm -p -f $tmp
        }
      }

      def --wrapped appimage [...rest] {
        with-env { PATH: ($env.PATH | prepend "${appimageShims}/bin") } {
          ^${lib.getExe appimage-run'} ...$rest
        }
      }

      def --wrapped with-secrets [...rest] {
        let dir = ($env.HOME | path join '.secrets')
        let secrets = if ($dir | path exists) {
          ls $dir
          | where type in ["file" "symlink"]
          | each { |f| { ($f.name | path basename): (open --raw $f.name | str trim) } }
          | into record
        } else { {} }
        with-env $secrets { run-external $rest.0 ...($rest | skip 1) }
      }

      const dvt_templates = {
        elm: [e]
        go: [g]
        haskell: [h]
        java: [j]
        javascript: [js]
        rust: [r]
        typescript: [ts]
        typst: [t]
      }

      def "nu-complete dvt" [] {
        $dvt_templates
        | transpose name shorts
        | each {|r|
          [{ value: $r.name, description: $"short: ($r.shorts | str join ', ')" }]
          | append ($r.shorts | each {|s| { value: $s, description: $"= ($r.name)" } })
        }
        | flatten
      }

      # Scaffold a new project from one of my flake templates
      #
      # Templates (short forms in brackets):
      #   elm [e]          go [g]           haskell [h]      java [j]
      #   javascript [js]  rust [r]         typescript [ts]  typst [t]
      #
      # Tab completion lists every name and short form.
      def --env dvt [
        template: string@"nu-complete dvt"  # Template name or short form (typst, rust, t, r, ts, etc.)
        name?: string     # Optional project name
      ] {
        let key = ($template | str lowercase)
        let chosen = (
          $dvt_templates
          | transpose name shorts
          | where {|r| $r.name == $key or $key in $r.shorts }
          | get -o 0.name 
        ) 
        if $chosen == null {
          print $"Unknown template: ($key)"
          print $"Available: ($dvt_templates | columns | str join ', ')"
          return
        }

        let project_name = ($name | default "my-project")
        mkdir $project_name
        cd $project_name
        nix flake init -t $"${dotfiles}#($chosen)"
        direnv allow
        print $"✅ Project ($project_name) initialized with ($chosen)"
      }

      def find-pkms [] {
          let explicit = ($env | get -o PKMS_DIR)
          if $explicit != null and ($explicit | path type) == "dir" { return $explicit }

          let cache = ($nu.cache-dir | path join "pkms-path")
          if ($cache | path exists) {
            let cached = (open --raw $cache | str trim)
            if ($cached | path type) == "dir" { return $cached }
          }
          
          let name = ($env | get -o PKMS_NAME | default "PKMS")
          let found = (
            glob $"($env.HOME)/**/($name)" --depth 5
            | where {|p| ($p | path type) == "dir" }
            | get -o 0
          )
          if $found == null { return null }
          mkdir ($cache | path dirname)
          $found | save --force $cache
          $found
      }

      def parse-fm [file: string] {
          let raw = (open --raw $file)
          if not ($raw | str starts-with "---") { return {} }
          let fm_block = ($raw | str replace -r '(?s)^---\n(.*?)\n---.*' '$1')
          let parsed = (try { $fm_block | from yaml } catch { {} })
          # from yaml returns a bare string for scalar frontmatter — guard against it
          if ($parsed | describe | str starts-with "record") { $parsed } else { {} }
      }

      def f [...terms: string] {
          
          if ($terms | is-empty) {
              print "Usage: f <term> [term2 ...]"
              print "Quoted phrases: f 'international law' extradition"
              return
          }

          let pkms = (find-pkms)
          if $pkms == null {
            print "No PKMS directory found under $HOME (depth 5). Is it named 'PKMS'?"
            return
          }

          let seed = (try { rg -ilF --glob '*.md' ($terms | first) $pkms | lines } catch { [] })

          $seed
          | each { |f|
              let term_hits = (
                  $terms | each { |t| try { rg -icF $t $f | into int } catch { 0 } }
              )
              { f: $f, term_hits: $term_hits }
          }
          | where { |r| $r.term_hits | all { |h| $h > 0 } }
          | each { |r|
              let fm    = (parse-fm $r.f)
              let raw_tags  = ($fm | get -o tags | default [])
              let tags  = (
                (if ($raw_tags | describe | str starts-with "list") { $raw_tags } else { [$raw_tags] })
                | each { into string }
              )
              {
                  file:       ($r.f | path relative-to $pkms)
                  title:      ($fm | get -o title | default ($r.f | path basename))
                  tags:       $tags
                  hits:       ($r.term_hits | math sum)
                  matched_in: (
                      if ($terms | any { |t| $tags | any { |tag| str contains --ignore-case $t } })
                      { "tags+content" } else { "content only" }
                  )
              }
          }
          | sort-by hits --reverse
      }
    '';

    shellAliases = {
      vi = "hx";
      vim = "hx";
      nano = "hx";
      g = "git";
      lla = "ls -la";
      la = "ls -a";
      ll = "ls -l";
      l = "ls";
      tb = "nc termbin.com 9999";
    };
  };
}
