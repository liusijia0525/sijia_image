import { fileIo, fileUri } from '@kit.CoreFileKit'

function canAccess(path: string): boolean {
  try {
    return fileIo.accessSync(path)
  } catch (_error) {
    return false
  }
}

// Both image decoding and cached-path lookup must resolve the same file. Dart
// supplies file:///absolute/path; CoreFileKit also supplies file://bundle/path.
export function localImageFilePath(url: string): string {
  if (!url.startsWith('file://')) {
    throw new Error('Expected an image file URI')
  }
  const rawPath = url.substring('file://'.length)
  if (rawPath.length === 0 || /[\u0000-\u001f\u007f]/.test(rawPath)) {
    throw new Error('Invalid image file URI path')
  }
  if (!rawPath.startsWith('/') && rawPath.indexOf('/') < 1) {
    throw new Error('Image file URI is missing an absolute path')
  }
  const rawFileExists = rawPath.startsWith('/') && canAccess(rawPath)
  // A legacy file://${path} may contain literal #, ? or malformed % escapes.
  // Accept that spelling only if it names an existing file, never by dropping
  // a query/fragment or partially decoding the filename.
  if (rawPath.includes('#') || rawPath.includes('?')) {
    if (rawFileExists) return rawPath
    throw new Error('Image file URI must encode # and ? in the filename')
  }

  let path: string
  try {
    if (rawPath.startsWith('/')) {
      // Decode the Dart URI exactly once: %2520 must remain the filename %20.
      path = decodeURIComponent(rawPath)
    } else {
      // FileUri.path already decodes a CoreFileKit URI. Do not decode it again.
      path = new fileUri.FileUri(url).path
    }
  } catch (_error) {
    if (rawFileExists) return rawPath
    throw new Error('Invalid percent-encoded image file URI')
  }
  if (!path.startsWith('/') || /[\u0000-\u001f\u007f]/.test(path)) {
    throw new Error('Invalid absolute image file URI path')
  }
  // Preserve existing legacy filenames such as literal "%20.png" while giving
  // a standard encoded URI precedence when its decoded target exists.
  if (path !== rawPath && !canAccess(path) && rawFileExists) return rawPath
  return path
}
