/**
 * How the member last used the editor: 'rich' or 'html'. Every editor on the site keeps the
 * choice under this one key.
 */
export const storedEditorMode = () => {
  try {
    if (localStorage.getItem('e2_editor_mode') === 'html') return 'html'
  } catch (e) {
    // localStorage may not be available
  }
  return 'rich'
}
