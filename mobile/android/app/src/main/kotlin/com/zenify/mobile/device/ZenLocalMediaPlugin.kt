package com.zenify.mobile.device

import android.content.ContentUris
import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.media.MediaMetadataRetriever
import android.net.Uri
import android.os.Build
import android.provider.MediaStore
import android.util.Size
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import java.io.File
import java.io.FileOutputStream

class ZenLocalMediaPlugin : FlutterPlugin, MethodChannel.MethodCallHandler {
    private lateinit var channel: MethodChannel
    private lateinit var context: Context
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.IO)

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        context = binding.applicationContext
        channel = MethodChannel(binding.binaryMessenger, "com.zenify.mobile/local_media")
        channel.setMethodCallHandler(this)
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        channel.setMethodCallHandler(null)
        scope.cancel()
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "scanAudio" -> {
                scope.launch {
                    try {
                        val items = queryAudio()
                        withContext(Dispatchers.Main) { result.success(items) }
                    } catch (_: SecurityException) {
                        withContext(Dispatchers.Main) { result.success(emptyList<Map<String, Any?>>()) }
                    } catch (e: Exception) {
                        withContext(Dispatchers.Main) { result.error("SCAN_AUDIO_ERR", e.message, null) }
                    }
                }
            }
            "scanVideos" -> {
                scope.launch {
                    try {
                        val items = queryVideos()
                        withContext(Dispatchers.Main) { result.success(items) }
                    } catch (_: SecurityException) {
                        withContext(Dispatchers.Main) { result.success(emptyList<Map<String, Any?>>()) }
                    } catch (e: Exception) {
                        withContext(Dispatchers.Main) { result.error("SCAN_VIDEO_ERR", e.message, null) }
                    }
                }
            }
            "thumbnail" -> {
                val raw = call.argument<String>("uri")
                val video = call.argument<Boolean>("video") == true
                scope.launch {
                    val path = try {
                        val uri = Uri.parse(raw.orEmpty())
                        if (uri.scheme != "content" || uri.authority != "media") null
                        else {
                            val file = File(artCacheDir(), "lazy_${if (video) "v" else "a"}_${uri.toString().hashCode()}.jpg")
                            saveThumbnailIfNeeded(file) {
                                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                                    try { context.contentResolver.loadThumbnail(uri, Size(480, 480), null) }
                                    catch (_: Exception) { embeddedThumbnail(uri, video) }
                                } else embeddedThumbnail(uri, video)
                            }
                        }
                    } catch (_: Exception) { null }
                    withContext(Dispatchers.Main) { result.success(path) }
                }
            }
            else -> result.notImplemented()
        }
    }

    private fun embeddedThumbnail(uri: Uri, video: Boolean): Bitmap? {
        val retriever = MediaMetadataRetriever()
        return try {
            retriever.setDataSource(context, uri)
            val bitmap = if (video) retriever.getFrameAtTime(0) else {
                val bytes = retriever.embeddedPicture ?: return null
                val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
                BitmapFactory.decodeByteArray(bytes, 0, bytes.size, bounds)
                var sample = 1
                while (maxOf(bounds.outWidth, bounds.outHeight) / sample > 960) sample *= 2
                BitmapFactory.decodeByteArray(bytes, 0, bytes.size, BitmapFactory.Options().apply { inSampleSize = sample })
            }
            if (bitmap == null) null else {
                val scale = minOf(1f, 480f / maxOf(bitmap.width, bitmap.height))
                if (scale == 1f) bitmap else Bitmap.createScaledBitmap(bitmap, maxOf(1, (bitmap.width * scale).toInt()), maxOf(1, (bitmap.height * scale).toInt()), true).also { if (it !== bitmap) bitmap.recycle() }
            }
        } finally { retriever.release() }
    }

    private fun artCacheDir(): File {
        val dir = File(context.cacheDir, "device_art")
        if (!dir.exists()) dir.mkdirs()
        return dir
    }

    private fun pruneStaleArt(dir: File) {
        try {
            val cutoff = System.currentTimeMillis() - 14L * 24L * 60L * 60L * 1000L
            dir.listFiles()?.forEach { f ->
                if (f.isFile && f.lastModified() < cutoff) {
                    f.delete()
                }
            }
        } catch (_: Exception) {}
    }

    private fun saveThumbnailIfNeeded(file: File, loader: () -> Bitmap?): String? {
        if (file.exists() && file.length() > 0) {
            file.setLastModified(System.currentTimeMillis())
            return file.absolutePath
        }
        return try {
            val bmp = loader() ?: return null
            FileOutputStream(file).use { out ->
                bmp.compress(Bitmap.CompressFormat.JPEG, 82, out)
            }
            bmp.recycle()
            if (file.exists() && file.length() > 0) file.absolutePath else null
        } catch (_: Exception) {
            null
        }
    }

    private fun queryAudio(): List<Map<String, Any?>> {
        val out = ArrayList<Map<String, Any?>>()
        val artDir = artCacheDir()
        pruneStaleArt(artDir)
        val projection = arrayOf(
            MediaStore.Audio.Media._ID,
            MediaStore.Audio.Media.TITLE,
            MediaStore.Audio.Media.ARTIST,
            MediaStore.Audio.Media.ALBUM,
            MediaStore.Audio.Media.ALBUM_ID,
            MediaStore.Audio.Media.TRACK,
            MediaStore.Audio.Media.DURATION,
            MediaStore.Audio.Media.DATE_ADDED,
            MediaStore.Audio.Media.SIZE,
            MediaStore.Audio.Media.MIME_TYPE,
            MediaStore.Audio.Media.BUCKET_DISPLAY_NAME,
        )
        val selection = "${MediaStore.Audio.Media.IS_MUSIC} != 0 OR ${MediaStore.Audio.Media.MIME_TYPE} LIKE 'audio/%'"
        val sortOrder = "${MediaStore.Audio.Media.DATE_ADDED} DESC"
        var thumbBudget = 60

        context.contentResolver.query(
            MediaStore.Audio.Media.EXTERNAL_CONTENT_URI,
            projection,
            selection,
            null,
            sortOrder
        )?.use { cursor ->
            val idCol = cursor.getColumnIndexOrThrow(MediaStore.Audio.Media._ID)
            val titleCol = cursor.getColumnIndexOrThrow(MediaStore.Audio.Media.TITLE)
            val artistCol = cursor.getColumnIndexOrThrow(MediaStore.Audio.Media.ARTIST)
            val albumCol = cursor.getColumnIndexOrThrow(MediaStore.Audio.Media.ALBUM)
            val albumIdCol = cursor.getColumnIndexOrThrow(MediaStore.Audio.Media.ALBUM_ID)
            val trackCol = cursor.getColumnIndex(MediaStore.Audio.Media.TRACK)
            val durCol = cursor.getColumnIndexOrThrow(MediaStore.Audio.Media.DURATION)
            val dateCol = cursor.getColumnIndexOrThrow(MediaStore.Audio.Media.DATE_ADDED)
            val sizeCol = cursor.getColumnIndexOrThrow(MediaStore.Audio.Media.SIZE)
            val mimeCol = cursor.getColumnIndex(MediaStore.Audio.Media.MIME_TYPE)
            val bucketCol = cursor.getColumnIndex(MediaStore.Audio.Media.BUCKET_DISPLAY_NAME)

            while (cursor.moveToNext()) {
                val mime = if (mimeCol >= 0) cursor.getString(mimeCol)?.lowercase().orEmpty() else ""
                if (mime.startsWith("video/")) continue
                val id = cursor.getLong(idCol)
                val durationMs = cursor.getLong(durCol)
                val sizeBytes = cursor.getLong(sizeCol)
                if (durationMs < 1000L && sizeBytes < 20000L) continue

                val contentUri = ContentUris.withAppendedId(MediaStore.Audio.Media.EXTERNAL_CONTENT_URI, id)
                val albumId = cursor.getLong(albumIdCol)
                val title = cursor.getString(titleCol)?.takeIf { it.isNotBlank() } ?: "Unknown Track"
                val rawArtist = cursor.getString(artistCol)
                val artist = if (rawArtist.isNullOrBlank() || rawArtist == "<unknown>") "Unknown Artist" else rawArtist
                val rawAlbum = cursor.getString(albumCol)
                val album = if (rawAlbum.isNullOrBlank() || rawAlbum == "<unknown>") "Device Music" else rawAlbum

                val artPath = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                    val artFile = File(artDir, "alb_$albumId.jpg")
                    if (artFile.exists() && artFile.length() > 0) {
                        artFile.absolutePath
                    } else if (thumbBudget > 0) {
                        thumbBudget--
                        saveThumbnailIfNeeded(artFile) {
                            context.contentResolver.loadThumbnail(contentUri, Size(300, 300), null)
                        }
                    } else null
                } else {
                    null
                }

                val folder = if (bucketCol >= 0) cursor.getString(bucketCol)?.takeIf { it.isNotBlank() } else null
                out.add(
                    mapOf(
                        "id" to id.toString(),
                        "title" to title,
                        "artist" to artist,
                        "album" to album,
                        "folder" to (folder ?: ""),
                        "albumId" to albumId.toString(),
                        "trackNumber" to (if (trackCol >= 0) cursor.getInt(trackCol) else 0),
                        "durationMs" to durationMs,
                        "dateAdded" to cursor.getLong(dateCol),
                        "sizeBytes" to cursor.getLong(sizeCol),
                        "uri" to contentUri.toString(),
                        "artPath" to artPath,
                    )
                )
            }
        }
        return out
    }

    private fun queryVideos(): List<Map<String, Any?>> {
        val out = ArrayList<Map<String, Any?>>()
        val artDir = artCacheDir()
        pruneStaleArt(artDir)
        val projection = arrayOf(
            MediaStore.Video.Media._ID,
            MediaStore.Video.Media.TITLE,
            MediaStore.Video.Media.DISPLAY_NAME,
            MediaStore.Video.Media.ARTIST,
            MediaStore.Video.Media.BUCKET_DISPLAY_NAME,
            MediaStore.Video.Media.DURATION,
            MediaStore.Video.Media.DATE_ADDED,
            MediaStore.Video.Media.SIZE,
            MediaStore.Video.Media.MIME_TYPE,
        )
        val selection: String? = null
        val sortOrder = "${MediaStore.Video.Media.DATE_ADDED} DESC"
        var thumbBudget = 40

        context.contentResolver.query(
            MediaStore.Video.Media.EXTERNAL_CONTENT_URI,
            projection,
            selection,
            null,
            sortOrder
        )?.use { cursor ->
            val idCol = cursor.getColumnIndexOrThrow(MediaStore.Video.Media._ID)
            val titleCol = cursor.getColumnIndex(MediaStore.Video.Media.TITLE)
            val nameCol = cursor.getColumnIndex(MediaStore.Video.Media.DISPLAY_NAME)
            val artistCol = cursor.getColumnIndex(MediaStore.Video.Media.ARTIST)
            val bucketCol = cursor.getColumnIndex(MediaStore.Video.Media.BUCKET_DISPLAY_NAME)
            val durCol = cursor.getColumnIndex(MediaStore.Video.Media.DURATION)
            val dateCol = cursor.getColumnIndex(MediaStore.Video.Media.DATE_ADDED)
            val sizeCol = cursor.getColumnIndex(MediaStore.Video.Media.SIZE)
            val mimeCol = cursor.getColumnIndex(MediaStore.Video.Media.MIME_TYPE)

            while (cursor.moveToNext()) {
                val mime = if (mimeCol >= 0) cursor.getString(mimeCol)?.lowercase().orEmpty() else ""
                if (mime.startsWith("audio/")) continue
                val id = cursor.getLong(idCol)
                val durationMs = if (durCol >= 0) cursor.getLong(durCol) else 0L
                val sizeBytes = if (sizeCol >= 0) cursor.getLong(sizeCol) else 0L
                if (durationMs in 1..999 && sizeBytes < 50_000L) continue

                val contentUri = ContentUris.withAppendedId(MediaStore.Video.Media.EXTERNAL_CONTENT_URI, id)
                val rawTitle = if (titleCol >= 0) cursor.getString(titleCol) else null
                val displayName = if (nameCol >= 0) cursor.getString(nameCol)?.replace(Regex("\\.[^.]+$"), "") else null
                val title = rawTitle?.takeIf { it.isNotBlank() } ?: displayName ?: "Device Video"
                val rawArtist = if (artistCol >= 0) cursor.getString(artistCol) else null
                val bucket = if (bucketCol >= 0) cursor.getString(bucketCol) else null
                val artist = if (!rawArtist.isNullOrBlank() && rawArtist != "<unknown>") {
                    rawArtist
                } else {
                    "Unknown Artist"
                }

                val artFile = File(artDir, "vid_$id.jpg")
                val artPath = if (artFile.exists() && artFile.length() > 0) {
                    artFile.absolutePath
                } else if (thumbBudget > 0) {
                    thumbBudget--
                    saveThumbnailIfNeeded(artFile) {
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                            context.contentResolver.loadThumbnail(contentUri, Size(480, 270), null)
                        } else {
                            @Suppress("DEPRECATION")
                            MediaStore.Video.Thumbnails.getThumbnail(
                                context.contentResolver,
                                id,
                                MediaStore.Video.Thumbnails.MINI_KIND,
                                null
                            )
                        }
                    }
                } else null

                out.add(
                    mapOf(
                        "id" to id.toString(),
                        "title" to title,
                        "artist" to artist,
                        "album" to "Device Video",
                        "folder" to (bucket ?: ""),
                        "durationMs" to durationMs,
                        "dateAdded" to (if (dateCol >= 0) cursor.getLong(dateCol) else 0L),
                        "sizeBytes" to sizeBytes,
                        "uri" to contentUri.toString(),
                        "artPath" to artPath,
                    )
                )
            }
        }
        return out
    }
}
