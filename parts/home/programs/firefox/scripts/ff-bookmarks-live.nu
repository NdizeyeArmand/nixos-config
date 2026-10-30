#!/usr/bin/env nu

# Extract live Firefox bookmarks from places.sqlite into the the JSON shape home-manager's `bookmarks.settings` expects
#
# Usage based on sources (pick one):
#   live DB (default)   nu ff-bookmarks-live.nu
#   live DB (default)   nu ff-bookmarks-live.nu --profile ~/.mozilla/firefox/profile_0 --out ../bookmarks.json
#   Firefox JSON backup nu ff-bookmarks-live.nu --from-backup ~/Downloads/bookmarks-2026-10-30.json --out ../bookmarks.json
#
# Safety: refuses to replace a populated --out file with a nearly empty result
# unless --force is given.


def detect_profile [] {
  let base = ($env.HOME | path join ".mozilla" "firefox")

  let managed = ($base | path join "profile_0")
  if ($managed | path exists) { return $managed }
  
  let candidates = (
    ls $base
    | where type == "dir"
    | get name
    | where { |p| ($p | path basename) =~ '\.default' }
    | sort
  )
  if ($candidates | is-empty) {
    error make { msg: $"No Firefox profile found under ($base)" }
  }

  let release = ($candidates | where { |p| ($p | path basename) =~ 'default-release' })
  if not ($release | is-empty) { $release | first } else { $candidates | first }
}

# ---------- source 1: live places.sqlite ----------

def folder_id [bookmarks: table, guid: string] {
  let row = ($bookmarks | where guid == $guid | get 0?)
  if $row == null {
    error make { msg: $"Bookmark root GUID not found: ($guid)" }
  }
  $row.id
}

def collect_item [bookmarks: table, places: table, row: record] {
  match $row.type {
    1 => {
      let place = ($places | where id == $row.fk | get 0?)
      if $place == null { return null }
      let url = ($place.url? | default "")
      if ($url | is-empty) { return null }
      [{ name: ($row.title? | default ""), url: $url }]
    }
    2 => {
      [{
        name: ($row.title? | default ""),
        bookmarks: (collect_children $bookmarks $places $row.id)
      }]
    }
    _ => { null }
  } 
}

def collect_children [bookmarks: table, places: table, parent_id: int] {
  $bookmarks
  | where parent == $parent_id
  | sort-by position
  | each { |row| collect_item $bookmarks $places $row }
  | where { |x| $x != null }
  | flatten
}

def read_live [profile_dir: string] {
  print $"Using profile: ($profile_dir)"

  let tmp_db = $"/tmp/ff_places_(date now | format date '%s').sqlite"
  let tmp_wal = $"($tmp_db)-wal"
  let tmp_shm = $"($tmp_db)-shm"

  cp $"($profile_dir)/places.sqlite" $tmp_db
  if ($"($profile_dir)/places.sqlite-wal" | path exists) { cp $"($profile_dir)/places.sqlite-wal" $tmp_wal }
  if ($"($profile_dir)/places.sqlite-shm" | path exists) { cp $"($profile_dir)/places.sqlite-shm" $tmp_shm }

  open $tmp_db | query db "PRAGMA wal_checkpoint(FULL);" | ignore
  let bookmarks = (open $tmp_db | query db "SELECT * FROM moz_bookmarks")
  let places = (open $tmp_db | query db "SELECT id, url FROM moz_places")
  rm --force $tmp_db $tmp_wal $tmp_shm

  let toolbar = (collect_children $bookmarks $places (folder_id $bookmarks "toolbar_____"))
  let menu = (collect_children $bookmarks $places (folder_id $bookmarks "menu________"))
  let unfiled = (collect_children $bookmarks $places (folder_id $bookmarks "unfiled_____"))

  { toolbar: $toolbar, rest: ($menu ++ $unfiled) }
}

# ---------- source 2: Firefox JSON backup (Library > Import and Backup > Backup...) ----------

def backup_item [node: record] {
  match ($node | get type? | default "") {
    "text/x-moz-place" => {
      let url = ($node | get uri? | default "")
      if ($url | is-empty) or ($url | str starts-with "place:") { [] } else {
        [{ name: ($node | get title? | default ""), url: $url }]
      }
    }
    "text/x-moz-place-container" => {
      [{ name: ($node | get title? | default ""), bookmarks: (backup_children $node) }]
    }
    _ => { [] }
  }
}

def backup_children [node: record] {
  $node | get children? | default [] | each { |c| backup_item $c } | flatten
}

def backup_root [root: record, guid: string] {
  let r = ($root | get children? | default [] | where guid == $guid | get 0?)
  if $r == null { [] } else { backup_children $r }
}

def read_backup [file: path] {
  let root = (open $file)
  {
    toolbar: (backup_root $root "toolbar_____")
    rest: ((backup_root $root "menu________") ++ (backup_root $root "unfiled_____"))
  }
}

# ---------- shaping + safety ----------

def build_settings [parts: record] {
  let folders = ($parts.rest | where { |i| ($i | get bookmarks?) != null })
  let urls = ($parts.rest | where { |i| ($i | get url?) != null })

  let toolbar = [{ toolbar: true, bookmarks: $parts.toolbar }]
  let menu = ($folders | each { |f| { toolbar: false, name: $f.name, bookmarks: $f.bookmarks } })
  let unsorted = if ($urls | is-empty) { [] } else { [{ toolbar: false, name: "Unsorted", bookmarks: $urls }] }

  $toolbar ++ $menu ++ $unsorted
}

def count_urls [items: list] {
  $items
  | each { |i|
      if ($i | get url? | is-not-empty) { 1 } else { count_urls ($i | get bookmarks? | default []) }
    }
  | math sum
}

def count_settings [settings: list] {
  $settings | each { |s| count_urls $s.bookmarks } | math sum
}


let default_out = ($env.FILE_PWD | path join ".." "bookmarks.json")
def main [
  --profile: path = "",
  --from-backup: path = "",
  --out: path,
  --force
] {
  let out = if ($out | is-empty) {
    $default_out
  } else {
    $out
  }

  let parts = if ($from_backup | is-not-empty) {
    print $"Reading Firefox Backup: ($from_backup)"
    read_backup $from_backup
  } else {
    read_live (if ($profile | is-empty) { detect_profile } else { $profile })
  }

  let result = { force: true, settings: (build_settings $parts) }

  let new_count = (count_settings $result.settings)
  let old_count = if ($out | path exists) {
    try { count_settings (open $out | get settings) } catch { 0 }
  } else { 0 }

  if (not $force) and $old_count >= 10 and $new_count < ($old_count / 2) {
    error make { msg: $"Refusing to overwrite ($out): it has ($old_count) bookmarks but the source only has ($new_count). Re-run with --force if that is intended." }
  }
  
  let tmp_out = $"($out).tmp"
  $result | to json --indent 2 | save --force $out
  mv --force $tmp_out $out
  print $"Bookmarks written to ($out) \(($new_count) bookmarks\)"
} 
