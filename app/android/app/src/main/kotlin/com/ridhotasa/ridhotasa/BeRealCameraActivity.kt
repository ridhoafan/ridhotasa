package com.ridhotasa.ridhotasa

import android.Manifest
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.Color
import android.graphics.Outline
import android.graphics.drawable.GradientDrawable
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.util.TypedValue
import android.view.Gravity
import android.view.View
import android.view.ViewOutlineProvider
import android.widget.FrameLayout
import android.widget.LinearLayout
import android.widget.TextView
import android.widget.Toast
import androidx.appcompat.app.AppCompatActivity
import androidx.camera.core.Camera
import androidx.camera.core.CameraInfo
import androidx.camera.core.CameraSelector
import androidx.camera.core.ConcurrentCamera
import androidx.camera.core.ImageCapture
import androidx.camera.core.ImageCaptureException
import androidx.camera.core.Preview
import androidx.camera.core.UseCaseGroup
import androidx.camera.lifecycle.ProcessCameraProvider
import androidx.camera.view.PreviewView
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import java.io.File
import java.util.concurrent.ExecutorService
import java.util.concurrent.Executors
import java.util.concurrent.atomic.AtomicBoolean
import java.util.concurrent.atomic.AtomicInteger

/**
 * Native CameraX 1.4.1 BeReal Dual-Camera Capture Activity for `ridhotasa`.
 *
 * - Attempts true hardware `ConcurrentCamera` (simultaneous Back + Front live preview
 *   and simultaneous dual JPEG capture) when supported by the device.
 * - Falls back automatically and seamlessly to ~350ms fast sequential capture
 *   (Back -> "Tahan senyum!" -> Front) if concurrent hardware is busy or unsupported.
 */
class BeRealCameraActivity : AppCompatActivity() {
    private lateinit var primaryPreview: PreviewView
    private lateinit var secondaryPreview: PreviewView
    private lateinit var secondaryCard: FrameLayout
    private lateinit var statusPill: TextView
    private lateinit var flashButton: TextView
    private lateinit var zoomButton: TextView
    private lateinit var shutterOuter: FrameLayout
    private lateinit var shutterInner: View

    private lateinit var cameraExecutor: ExecutorService
    private val mainHandler = Handler(Looper.getMainLooper())

    private var cameraProvider: ProcessCameraProvider? = null
    private var primaryCamera: Camera? = null
    private var primaryCapture: ImageCapture? = null
    private var secondaryCapture: ImageCapture? = null

    private var isConcurrentActive = false
    private var swapped = false // false => Back is primary, Front is secondary
    private var flashMode = ImageCapture.FLASH_MODE_AUTO
    private var zoom2x = false
    private val isCapturing = AtomicBoolean(false)

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        cameraExecutor = Executors.newSingleThreadExecutor()
        buildUi()

        if (ContextCompat.checkSelfPermission(this, Manifest.permission.CAMERA)
            == PackageManager.PERMISSION_GRANTED
        ) {
            startCameraProvider()
        } else {
            ActivityCompat.requestPermissions(
                this,
                arrayOf(Manifest.permission.CAMERA),
                REQ_CAMERA_PERMISSION
            )
        }
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == REQ_CAMERA_PERMISSION &&
            grantResults.isNotEmpty() &&
            grantResults[0] == PackageManager.PERMISSION_GRANTED
        ) {
            startCameraProvider()
        } else {
            Toast.makeText(this, "Izin kamera dibutuhkan untuk BeReal", Toast.LENGTH_SHORT).show()
            setResult(RESULT_CANCELED)
            finish()
        }
    }

    private fun dp(value: Int): Int =
        TypedValue.applyDimension(
            TypedValue.COMPLEX_UNIT_DIP,
            value.toFloat(),
            resources.displayMetrics
        ).toInt()

    private fun pillDrawable(fillColor: Int, strokeColor: Int = Color.TRANSPARENT, radiusDp: Int = 999): GradientDrawable =
        GradientDrawable().apply {
            shape = GradientDrawable.RECTANGLE
            cornerRadius = dp(radiusDp).toFloat()
            setColor(fillColor)
            if (strokeColor != Color.TRANSPARENT) {
                setStroke(dp(1), strokeColor)
            }
        }

    private fun buildUi() {
        val root = FrameLayout(this).apply {
            setBackgroundColor(Color.parseColor("#141210"))
        }

        // Full-screen primary preview
        primaryPreview = PreviewView(this).apply {
            scaleType = PreviewView.ScaleType.FILL_CENTER
            implementationMode = PreviewView.ImplementationMode.COMPATIBLE
        }
        root.addView(
            primaryPreview,
            FrameLayout.LayoutParams(
                FrameLayout.LayoutParams.MATCH_PARENT,
                FrameLayout.LayoutParams.MATCH_PARENT
            )
        )

        // Floating rounded secondary PiP preview (tap to swap Back <-> Front)
        secondaryCard = FrameLayout(this).apply {
            val radius = dp(18).toFloat()
            background = GradientDrawable().apply {
                shape = GradientDrawable.RECTANGLE
                cornerRadius = radius
                setColor(Color.parseColor("#221E1B"))
                setStroke(dp(2), Color.parseColor("#FFFDF9"))
            }
            setPadding(dp(2), dp(2), dp(2), dp(2))
            outlineProvider = object : ViewOutlineProvider() {
                override fun getOutline(view: View, outline: Outline) {
                    outline.setRoundRect(0, 0, view.width, view.height, radius)
                }
            }
            clipToOutline = true
            elevation = dp(8).toFloat()
            visibility = View.GONE
            setOnClickListener {
                if (!isCapturing.get()) {
                    swapped = !swapped
                    bindCameras()
                }
            }
        }
        secondaryPreview = PreviewView(this).apply {
            scaleType = PreviewView.ScaleType.FILL_CENTER
            implementationMode = PreviewView.ImplementationMode.COMPATIBLE
        }
        secondaryCard.addView(
            secondaryPreview,
            FrameLayout.LayoutParams(
                FrameLayout.LayoutParams.MATCH_PARENT,
                FrameLayout.LayoutParams.MATCH_PARENT
            )
        )
        root.addView(
            secondaryCard,
            FrameLayout.LayoutParams(dp(114), dp(152)).apply {
                gravity = Gravity.TOP or Gravity.START
                topMargin = dp(88)
                marginStart = dp(16)
            }
        )

        // Top Bar: Close | Title + Mode | Flash + Swap
        val topBar = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            setPadding(dp(14), dp(42), dp(14), dp(10))
        }

        val closeBtn = makeCircleButton("✕") {
            setResult(RESULT_CANCELED)
            finish()
        }
        topBar.addView(closeBtn)

        val titleCol = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER
        }
        val titleText = TextView(this).apply {
            text = "BeReal · 2 Kamera"
            setTextColor(Color.parseColor("#FFFDF9"))
            textSize = 15f
            paint.isFakeBoldText = true
            gravity = Gravity.CENTER
        }
        statusPill = TextView(this).apply {
            text = "Menyiapkan kamera..."
            setTextColor(Color.parseColor("#F4C095"))
            textSize = 11f
            gravity = Gravity.CENTER
            background = pillDrawable(Color.parseColor("#AA1A1715"), Color.parseColor("#4DF4EFEA"))
            setPadding(dp(10), dp(3), dp(10), dp(3))
        }
        titleCol.addView(titleText)
        titleCol.addView(
            statusPill,
            LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.WRAP_CONTENT,
                LinearLayout.LayoutParams.WRAP_CONTENT
            ).apply { topMargin = dp(4) }
        )
        topBar.addView(
            titleCol,
            LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f)
        )

        flashButton = makeCircleButton("⚡A") { cycleFlash() }
        topBar.addView(
            flashButton,
            LinearLayout.LayoutParams(dp(44), dp(44)).apply { marginEnd = dp(8) }
        )

        val swapBtn = makeCircleButton("⇄") {
            if (!isCapturing.get()) {
                swapped = !swapped
                bindCameras()
            }
        }
        topBar.addView(swapBtn)

        root.addView(
            topBar,
            FrameLayout.LayoutParams(
                FrameLayout.LayoutParams.MATCH_PARENT,
                FrameLayout.LayoutParams.WRAP_CONTENT
            ).apply { gravity = Gravity.TOP }
        )

        // Bottom Controls: Zoom pill + Circular Shutter
        val bottomCol = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER_HORIZONTAL
            setPadding(dp(16), dp(12), dp(16), dp(34))
        }

        zoomButton = TextView(this).apply {
            text = "1x"
            setTextColor(Color.parseColor("#FFFDF9"))
            textSize = 13f
            paint.isFakeBoldText = true
            gravity = Gravity.CENTER
            background = pillDrawable(Color.parseColor("#B81A1715"), Color.parseColor("#66F4EFEA"))
            setPadding(dp(16), dp(7), dp(16), dp(7))
            setOnClickListener { toggleZoom() }
        }
        bottomCol.addView(
            zoomButton,
            LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.WRAP_CONTENT,
                LinearLayout.LayoutParams.WRAP_CONTENT
            ).apply { bottomMargin = dp(18) }
        )

        shutterOuter = FrameLayout(this).apply {
            background = GradientDrawable().apply {
                shape = GradientDrawable.OVAL
                setColor(Color.TRANSPARENT)
                setStroke(dp(4), Color.parseColor("#FFFDF9"))
            }
            setPadding(dp(6), dp(6), dp(6), dp(6))
            setOnClickListener { triggerCapture() }
        }
        shutterInner = View(this).apply {
            background = GradientDrawable().apply {
                shape = GradientDrawable.OVAL
                setColor(Color.parseColor("#E59866"))
            }
        }
        shutterOuter.addView(
            shutterInner,
            FrameLayout.LayoutParams(
                FrameLayout.LayoutParams.MATCH_PARENT,
                FrameLayout.LayoutParams.MATCH_PARENT
            )
        )
        bottomCol.addView(shutterOuter, LinearLayout.LayoutParams(dp(78), dp(78)))

        root.addView(
            bottomCol,
            FrameLayout.LayoutParams(
                FrameLayout.LayoutParams.MATCH_PARENT,
                FrameLayout.LayoutParams.WRAP_CONTENT
            ).apply { gravity = Gravity.BOTTOM }
        )

        setContentView(root)
    }

    private fun makeCircleButton(label: String, onClick: () -> Unit): TextView =
        TextView(this).apply {
            text = label
            setTextColor(Color.parseColor("#FFFDF9"))
            textSize = 14f
            paint.isFakeBoldText = true
            gravity = Gravity.CENTER
            background = GradientDrawable().apply {
                shape = GradientDrawable.OVAL
                setColor(Color.parseColor("#B81A1715"))
                setStroke(dp(1), Color.parseColor("#55F4EFEA"))
            }
            layoutParams = LinearLayout.LayoutParams(dp(44), dp(44))
            setOnClickListener { onClick() }
        }

    private fun startCameraProvider() {
        val future = ProcessCameraProvider.getInstance(this)
        future.addListener({
            try {
                cameraProvider = future.get()
                bindCameras()
            } catch (_: Throwable) {
                Toast.makeText(this, "Kamera tidak dapat dibuka", Toast.LENGTH_SHORT).show()
                setResult(RESULT_CANCELED)
                finish()
            }
        }, ContextCompat.getMainExecutor(this))
    }

    private fun bindCameras() {
        val provider = cameraProvider ?: return
        provider.unbindAll()
        isConcurrentActive = false
        primaryCamera = null
        primaryCapture = null
        secondaryCapture = null

        val primaryFacing = if (swapped) CameraSelector.LENS_FACING_FRONT else CameraSelector.LENS_FACING_BACK
        val secondaryFacing = if (swapped) CameraSelector.LENS_FACING_BACK else CameraSelector.LENS_FACING_FRONT

        // 1. Try true CameraX 1.4.1 ConcurrentCamera (simultaneous Back + Front)
        val concurrentPair = findConcurrentPair(provider, primaryFacing, secondaryFacing)
        if (concurrentPair != null) {
            try {
                val (primarySelector, secondarySelector) = concurrentPair
                val pPreview = Preview.Builder().build().also {
                    it.surfaceProvider = primaryPreview.surfaceProvider
                }
                val pCapture = ImageCapture.Builder()
                    .setCaptureMode(ImageCapture.CAPTURE_MODE_MINIMIZE_LATENCY)
                    .setFlashMode(flashMode)
                    .build()

                val sPreview = Preview.Builder().build().also {
                    it.surfaceProvider = secondaryPreview.surfaceProvider
                }
                val sCapture = ImageCapture.Builder()
                    .setCaptureMode(ImageCapture.CAPTURE_MODE_MINIMIZE_LATENCY)
                    .build()

                val primaryConfig = ConcurrentCamera.SingleCameraConfig(
                    primarySelector,
                    UseCaseGroup.Builder().addUseCase(pPreview).addUseCase(pCapture).build(),
                    this
                )
                val secondaryConfig = ConcurrentCamera.SingleCameraConfig(
                    secondarySelector,
                    UseCaseGroup.Builder().addUseCase(sPreview).addUseCase(sCapture).build(),
                    this
                )

                val concurrentCamera = provider.bindToLifecycle(listOf(primaryConfig, secondaryConfig))
                primaryCamera = concurrentCamera.cameras.firstOrNull()
                primaryCapture = pCapture
                secondaryCapture = sCapture
                isConcurrentActive = true

                secondaryCard.visibility = View.VISIBLE
                statusPill.text = "2 Kamera Aktif · Ketuk kotak untuk tukar"
                applyZoom()
                return
            } catch (_: Throwable) {
                // Fall back gracefully to fast sequential capture if concurrent bind fails.
                provider.unbindAll()
            }
        }

        // 2. Seamless fast sequential dual-camera fallback
        try {
            val primarySelector = CameraSelector.Builder().requireLensFacing(primaryFacing).build()
            val pPreview = Preview.Builder().build().also {
                it.surfaceProvider = primaryPreview.surfaceProvider
            }
            val pCapture = ImageCapture.Builder()
                .setCaptureMode(ImageCapture.CAPTURE_MODE_MINIMIZE_LATENCY)
                .setFlashMode(flashMode)
                .build()

            primaryCamera = provider.bindToLifecycle(this, primarySelector, pPreview, pCapture)
            primaryCapture = pCapture
            secondaryCard.visibility = View.GONE
            statusPill.text = if (swapped) {
                "Kamera Depan dulu · Otomatis lanjut Belakang"
            } else {
                "Kamera Belakang dulu · Otomatis lanjut Depan"
            }
            applyZoom()
        } catch (_: Throwable) {
            Toast.makeText(this, "Gagal menyiapkan kamera", Toast.LENGTH_SHORT).show()
            setResult(RESULT_CANCELED)
            finish()
        }
    }

    private fun findConcurrentPair(
        provider: ProcessCameraProvider,
        primaryFacing: Int,
        secondaryFacing: Int
    ): Pair<CameraSelector, CameraSelector>? {
        val pairs = try {
            provider.availableConcurrentCameraInfos
        } catch (_: Throwable) {
            emptyList()
        }
        for (pair in pairs) {
            val pInfo = pair.firstOrNull { it.lensFacing == primaryFacing }
            val sInfo = pair.firstOrNull { it.lensFacing == secondaryFacing }
            if (pInfo != null && sInfo != null) {
                return Pair(pInfo.cameraSelector, sInfo.cameraSelector)
            }
        }
        return null
    }

    private fun cycleFlash() {
        flashMode = when (flashMode) {
            ImageCapture.FLASH_MODE_AUTO -> ImageCapture.FLASH_MODE_ON
            ImageCapture.FLASH_MODE_ON -> ImageCapture.FLASH_MODE_OFF
            else -> ImageCapture.FLASH_MODE_AUTO
        }
        flashButton.text = when (flashMode) {
            ImageCapture.FLASH_MODE_ON -> "⚡"
            ImageCapture.FLASH_MODE_OFF -> "⚡×"
            else -> "⚡A"
        }
        primaryCapture?.flashMode = flashMode
    }

    private fun toggleZoom() {
        zoom2x = !zoom2x
        zoomButton.text = if (zoom2x) "2x" else "1x"
        applyZoom()
    }

    private fun applyZoom() {
        val cam = primaryCamera ?: return
        val maxZoom = cam.cameraInfo.zoomState.value?.maxZoomRatio ?: 2.0f
        val target = if (zoom2x) minOf(2.0f, maxZoom) else 1.0f
        cam.cameraControl.setZoomRatio(target)
    }

    private fun createOutputFile(prefix: String): File {
        val dir = File(cacheDir, "bereal")
        if (!dir.exists()) dir.mkdirs()
        return File(dir, "${prefix}_${System.currentTimeMillis()}.jpg")
    }

    private fun triggerCapture() {
        if (!isCapturing.compareAndSet(false, true)) return
        shutterOuter.alpha = 0.55f

        val primaryFile = createOutputFile("primary")
        val secondaryFile = createOutputFile("secondary")

        if (isConcurrentActive && primaryCapture != null && secondaryCapture != null) {
            statusPill.text = "Menjepret 2 kamera sekaligus..."
            val remaining = AtomicInteger(2)
            val failed = AtomicBoolean(false)

            val onDone = {
                if (remaining.decrementAndGet() == 0) {
                    mainHandler.post {
                        if (failed.get() || !primaryFile.exists()) {
                            // If concurrent capture errored on OEM driver, seamlessly fall back to sequential!
                            captureSequential(primaryFile, secondaryFile)
                        } else {
                            finishWithResult(primaryFile, secondaryFile)
                        }
                    }
                }
            }

            primaryCapture?.takePicture(
                ImageCapture.OutputFileOptions.Builder(primaryFile).build(),
                cameraExecutor,
                object : ImageCapture.OnImageSavedCallback {
                    override fun onImageSaved(output: ImageCapture.OutputFileResults) = onDone()
                    override fun onError(exc: ImageCaptureException) {
                        failed.set(true)
                        onDone()
                    }
                }
            )

            secondaryCapture?.takePicture(
                ImageCapture.OutputFileOptions.Builder(secondaryFile).build(),
                cameraExecutor,
                object : ImageCapture.OnImageSavedCallback {
                    override fun onImageSaved(output: ImageCapture.OutputFileResults) = onDone()
                    override fun onError(exc: ImageCaptureException) {
                        // Even if secondary failed, allow sequential fallback to capture both cleanly.
                        failed.set(true)
                        onDone()
                    }
                }
            )
            return
        }

        captureSequential(primaryFile, secondaryFile)
    }

    private fun captureSequential(primaryFile: File, secondaryFile: File) {
        val provider = cameraProvider ?: run {
            resetCaptureState()
            return
        }
        val capture = primaryCapture ?: run {
            resetCaptureState()
            return
        }

        statusPill.text = "Memotret kamera utama..."
        capture.takePicture(
            ImageCapture.OutputFileOptions.Builder(primaryFile).build(),
            cameraExecutor,
            object : ImageCapture.OnImageSavedCallback {
                override fun onImageSaved(output: ImageCapture.OutputFileResults) {
                    mainHandler.post {
                        statusPill.text = "Tahan senyum! Menangkap kamera kedua..."
                        val secondFacing = if (swapped) {
                            CameraSelector.LENS_FACING_BACK
                        } else {
                            CameraSelector.LENS_FACING_FRONT
                        }
                        try {
                            provider.unbindAll()
                            val secondSelector = CameraSelector.Builder()
                                .requireLensFacing(secondFacing)
                                .build()
                            val secondPreview = Preview.Builder().build().also {
                                it.surfaceProvider = primaryPreview.surfaceProvider
                            }
                            val secondCapture = ImageCapture.Builder()
                                .setCaptureMode(ImageCapture.CAPTURE_MODE_MINIMIZE_LATENCY)
                                .build()
                            provider.bindToLifecycle(
                                this@BeRealCameraActivity,
                                secondSelector,
                                secondPreview,
                                secondCapture
                            )
                            // Short 350ms settle window for front/back AE/AWB convergence
                            mainHandler.postDelayed({
                                secondCapture.takePicture(
                                    ImageCapture.OutputFileOptions.Builder(secondaryFile).build(),
                                    cameraExecutor,
                                    object : ImageCapture.OnImageSavedCallback {
                                        override fun onImageSaved(out2: ImageCapture.OutputFileResults) {
                                            mainHandler.post {
                                                finishWithResult(primaryFile, secondaryFile)
                                            }
                                        }

                                        override fun onError(exc: ImageCaptureException) {
                                            mainHandler.post {
                                                // Return primary even if second lens is unavailable
                                                finishWithResult(primaryFile, null)
                                            }
                                        }
                                    }
                                )
                            }, 350L)
                        } catch (_: Throwable) {
                            finishWithResult(primaryFile, null)
                        }
                    }
                }

                override fun onError(exc: ImageCaptureException) {
                    mainHandler.post {
                        Toast.makeText(
                            this@BeRealCameraActivity,
                            "Gagal mengambil foto, coba lagi ya",
                            Toast.LENGTH_SHORT
                        ).show()
                        resetCaptureState()
                    }
                }
            }
        )
    }

    private fun resetCaptureState() {
        isCapturing.set(false)
        shutterOuter.alpha = 1.0f
        bindCameras()
    }

    private fun finishWithResult(primaryFile: File, secondaryFile: File?) {
        val data = Intent().apply {
            putExtra(EXTRA_PRIMARY_PATH, primaryFile.absolutePath)
            putExtra(EXTRA_SECONDARY_PATH, secondaryFile?.takeIf { it.exists() }?.absolutePath ?: "")
            putExtra(EXTRA_SWAPPED, swapped)
        }
        setResult(RESULT_OK, data)
        finish()
    }

    override fun onDestroy() {
        mainHandler.removeCallbacksAndMessages(null)
        cameraExecutor.shutdown()
        super.onDestroy()
    }

    companion object {
        private const val REQ_CAMERA_PERMISSION = 4901
        const val EXTRA_PRIMARY_PATH = "primary_path"
        const val EXTRA_SECONDARY_PATH = "secondary_path"
        const val EXTRA_SWAPPED = "swapped"
    }
}
