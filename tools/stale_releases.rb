# Which releases' files asset_pipeline.rb deletes from the assets bucket (#5111).
#
# A page keeps loading its scripts from the release it was opened with, so a release's files stay
# for as long as somebody could reasonably have a page of it open.
KEEP_RELEASE_DAYS = 30

# uploaded_at: { "<sha>/" => Time its files were uploaded }
# keep: the prefixes to keep however old they are, so that a site that hasn't been deployed for a
#       while, and one that's rolled back, have their files
def stale_releases(uploaded_at, keep:, now: Time.now)
  oldest = now - (KEEP_RELEASE_DAYS * 24 * 60 * 60)
  uploaded_at.reject { |prefix, uploaded| keep.include?(prefix) || uploaded.nil? || uploaded >= oldest }.keys
end
