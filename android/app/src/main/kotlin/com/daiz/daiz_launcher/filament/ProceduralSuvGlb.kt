package com.daiz.daiz_launcher.filament

import org.json.JSONArray
import org.json.JSONObject
import java.nio.ByteBuffer
import java.nio.ByteOrder
import kotlin.math.PI
import kotlin.math.cos
import kotlin.math.sin

/**
 * 在用户尚未放入 assets/models/tiguan_2014.glb 时，于内存中生成轻量有效的 glTF 2.0 (.glb) 演示 SUV 模型，
 * 复用相同的 Filament gltfio PBR 渲染链路，确保零额外资产开销即可预览与交互。
 */
object ProceduralSuvGlb {

    private data class MaterialSpec(
        val name: String,
        val baseColor: FloatArray,
        val metallic: Float,
        val roughness: Float,
        val emissive: FloatArray? = null
    )

    private class MeshBuilder {
        val positions = ArrayList<Float>()
        val normals = ArrayList<Float>()
        val indices = ArrayList<Short>()

        fun addBox(
            cx: Float,
            cy: Float,
            cz: Float,
            hx: Float,
            hy: Float,
            hz: Float,
            taperTopX: Float = 1f,
            taperTopZ: Float = 1f
        ) {
            val topHx = hx * taperTopX
            val topHz = hz * taperTopZ

            val p = arrayOf(
                // 0..3 bottom (-Y)
                floatArrayOf(cx - hx, cy - hy, cz - hz),
                floatArrayOf(cx + hx, cy - hy, cz - hz),
                floatArrayOf(cx + hx, cy - hy, cz + hz),
                floatArrayOf(cx - hx, cy - hy, cz + hz),
                // 4..7 top (+Y)
                floatArrayOf(cx - topHx, cy + hy, cz - topHz),
                floatArrayOf(cx + topHx, cy + hy, cz - topHz),
                floatArrayOf(cx + topHx, cy + hy, cz + topHz),
                floatArrayOf(cx - topHx, cy + hy, cz + topHz)
            )

            addQuad(p[3], p[2], p[6], p[7], floatArrayOf(0f, 0f, 1f))   // +Z front
            addQuad(p[1], p[0], p[4], p[5], floatArrayOf(0f, 0f, -1f))  // -Z back
            addQuad(p[2], p[1], p[5], p[6], floatArrayOf(1f, 0f, 0f))   // +X right
            addQuad(p[0], p[3], p[7], p[4], floatArrayOf(-1f, 0f, 0f))  // -X left
            addQuad(p[7], p[6], p[5], p[4], floatArrayOf(0f, 1f, 0f))   // +Y top
            addQuad(p[0], p[1], p[2], p[3], floatArrayOf(0f, -1f, 0f))  // -Y bottom
        }

        fun addWheelCylinderX(
            cx: Float,
            cy: Float,
            cz: Float,
            radius: Float,
            halfWidth: Float,
            segments: Int = 18
        ) {
            val leftCenterIdx = (positions.size / 3).toShort()
            addVertex(cx - halfWidth, cy, cz, -1f, 0f, 0f)
            val rightCenterIdx = (positions.size / 3).toShort()
            addVertex(cx + halfWidth, cy, cz, 1f, 0f, 0f)

            val ringStart = (positions.size / 3)
            for (i in 0 until segments) {
                val a = (2.0 * PI * i / segments).toFloat()
                val ny = cos(a)
                val nz = sin(a)
                val y = cy + radius * ny
                val z = cz + radius * nz
                // side normals outward
                addVertex(cx - halfWidth, y, z, 0f, ny, nz)
                addVertex(cx + halfWidth, y, z, 0f, ny, nz)
                // cap normals along X
                addVertex(cx - halfWidth, y, z, -1f, 0f, 0f)
                addVertex(cx + halfWidth, y, z, 1f, 0f, 0f)
            }

            for (i in 0 until segments) {
                val next = (i + 1) % segments
                val i0 = ringStart + i * 4
                val i1 = ringStart + next * 4

                // tread
                indices.add((i0).toShort())
                indices.add((i1).toShort())
                indices.add((i1 + 1).toShort())
                indices.add((i0).toShort())
                indices.add((i1 + 1).toShort())
                indices.add((i0 + 1).toShort())

                // left cap (-X)
                indices.add(leftCenterIdx)
                indices.add((i1 + 2).toShort())
                indices.add((i0 + 2).toShort())

                // right cap (+X)
                indices.add(rightCenterIdx)
                indices.add((i0 + 3).toShort())
                indices.add((i1 + 3).toShort())
            }
        }

        private fun addQuad(
            a: FloatArray,
            b: FloatArray,
            c: FloatArray,
            d: FloatArray,
            n: FloatArray
        ) {
            val base = (positions.size / 3).toShort()
            addVertex(a[0], a[1], a[2], n[0], n[1], n[2])
            addVertex(b[0], b[1], b[2], n[0], n[1], n[2])
            addVertex(c[0], c[1], c[2], n[0], n[1], n[2])
            addVertex(d[0], d[1], d[2], n[0], n[1], n[2])
            indices.add(base)
            indices.add((base + 1).toShort())
            indices.add((base + 2).toShort())
            indices.add(base)
            indices.add((base + 2).toShort())
            indices.add((base + 3).toShort())
        }

        private fun addVertex(x: Float, y: Float, z: Float, nx: Float, ny: Float, nz: Float) {
            positions.add(x)
            positions.add(y)
            positions.add(z)
            normals.add(nx)
            normals.add(ny)
            normals.add(nz)
        }
    }

    fun buildDemoSuvGlb(): ByteBuffer {
        val materials = listOf(
            MaterialSpec("BodyPaint", floatArrayOf(0.84f, 0.87f, 0.91f, 1f), 0.72f, 0.24f),
            MaterialSpec("TrimBlack", floatArrayOf(0.09f, 0.10f, 0.12f, 1f), 0.15f, 0.65f),
            MaterialSpec("GlassDark", floatArrayOf(0.05f, 0.08f, 0.13f, 1f), 0.20f, 0.08f),
            MaterialSpec("AlloyRim", floatArrayOf(0.75f, 0.78f, 0.82f, 1f), 0.90f, 0.22f),
            MaterialSpec(
                "Headlight",
                floatArrayOf(0.92f, 0.97f, 1.0f, 1f),
                0.10f,
                0.15f,
                floatArrayOf(0.85f, 0.95f, 1.0f)
            ),
            MaterialSpec(
                "Taillight",
                floatArrayOf(0.85f, 0.08f, 0.10f, 1f),
                0.10f,
                0.20f,
                floatArrayOf(0.85f, 0.06f, 0.08f)
            )
        )

        val builders = Array(materials.size) { MeshBuilder() }

        // 0: BodyPaint — lower SUV body, hood, pillars/roof shell
        builders[0].apply {
            addBox(0f, 0.44f, 0.02f, 0.90f, 0.26f, 2.15f, 0.96f, 0.96f)
            addBox(0f, 0.56f, 1.32f, 0.84f, 0.14f, 0.76f, 0.94f, 0.92f) // hood
            addBox(0f, 0.96f, -0.32f, 0.75f, 0.28f, 1.12f, 0.88f, 0.78f) // cabin shell
        }

        // 1: TrimBlack — lower bumper, side skirts, grille, wheel arches, tires, roof rails
        builders[1].apply {
            addBox(0f, 0.21f, 0.02f, 0.92f, 0.08f, 2.18f)
            addBox(0f, 0.54f, 2.17f, 0.56f, 0.12f, 0.03f) // VW front grille
            addBox(-0.62f, 1.26f, -0.34f, 0.03f, 0.03f, 0.92f) // roof rail L
            addBox(0.62f, 1.26f, -0.34f, 0.03f, 0.03f, 0.92f)  // roof rail R
            val wheelZ = 1.32f
            val wheelX = 0.84f
            addWheelCylinderX(-wheelX, 0.34f, wheelZ, 0.34f, 0.13f)
            addWheelCylinderX(wheelX, 0.34f, wheelZ, 0.34f, 0.13f)
            addWheelCylinderX(-wheelX, 0.34f, -wheelZ, 0.34f, 0.13f)
            addWheelCylinderX(wheelX, 0.34f, -wheelZ, 0.34f, 0.13f)
        }

        // 2: GlassDark — windshield & side/rear greenhouse wrap
        builders[2].apply {
            addBox(0f, 0.95f, -0.30f, 0.76f, 0.21f, 1.14f, 0.89f, 0.81f)
        }

        // 3: AlloyRim — wheels inner hubs + mirror caps / chrome strip
        builders[3].apply {
            val wheelZ = 1.32f
            val wheelX = 0.86f
            addWheelCylinderX(-wheelX, 0.34f, wheelZ, 0.21f, 0.125f, 12)
            addWheelCylinderX(wheelX, 0.34f, wheelZ, 0.21f, 0.125f, 12)
            addWheelCylinderX(-wheelX, 0.34f, -wheelZ, 0.21f, 0.125f, 12)
            addWheelCylinderX(wheelX, 0.34f, -wheelZ, 0.21f, 0.125f, 12)
        }

        // 4: Headlight
        builders[4].apply {
            addBox(-0.66f, 0.56f, 2.15f, 0.17f, 0.06f, 0.04f)
            addBox(0.66f, 0.56f, 2.15f, 0.17f, 0.06f, 0.04f)
        }

        // 5: Taillight
        builders[5].apply {
            addBox(-0.64f, 0.62f, -2.14f, 0.19f, 0.055f, 0.04f)
            addBox(0.64f, 0.62f, -2.14f, 0.19f, 0.055f, 0.04f)
        }

        // Pack BIN chunk
        val binStream = ArrayList<Byte>()
        val bufferViews = JSONArray()
        val accessors = JSONArray()
        val primitives = JSONArray()

        fun appendFloatArray(data: List<Float>): Int {
            while (binStream.size % 4 != 0) binStream.add(0)
            val byteOffset = binStream.size
            val bb = ByteBuffer.allocate(data.size * 4).order(ByteOrder.LITTLE_ENDIAN)
            for (v in data) bb.putFloat(v)
            for (b in bb.array()) binStream.add(b)
            val viewIndex = bufferViews.length()
            bufferViews.put(
                JSONObject()
                    .put("buffer", 0)
                    .put("byteOffset", byteOffset)
                    .put("byteLength", data.size * 4)
                    .put("target", 34962)
            )
            return viewIndex
        }

        fun appendShortArray(data: List<Short>): Int {
            while (binStream.size % 4 != 0) binStream.add(0)
            val byteOffset = binStream.size
            val bb = ByteBuffer.allocate(data.size * 2).order(ByteOrder.LITTLE_ENDIAN)
            for (v in data) bb.putShort(v)
            for (b in bb.array()) binStream.add(b)
            val viewIndex = bufferViews.length()
            bufferViews.put(
                JSONObject()
                    .put("buffer", 0)
                    .put("byteOffset", byteOffset)
                    .put("byteLength", data.size * 2)
                    .put("target", 34963)
            )
            return viewIndex
        }

        for (matIdx in materials.indices) {
            val mb = builders[matIdx]
            if (mb.indices.isEmpty()) continue

            var minX = Float.POSITIVE_INFINITY
            var minY = Float.POSITIVE_INFINITY
            var minZ = Float.POSITIVE_INFINITY
            var maxX = Float.NEGATIVE_INFINITY
            var maxY = Float.NEGATIVE_INFINITY
            var maxZ = Float.NEGATIVE_INFINITY
            for (i in mb.positions.indices step 3) {
                val x = mb.positions[i]
                val y = mb.positions[i + 1]
                val z = mb.positions[i + 2]
                if (x < minX) minX = x
                if (y < minY) minY = y
                if (z < minZ) minZ = z
                if (x > maxX) maxX = x
                if (y > maxY) maxY = y
                if (z > maxZ) maxZ = z
            }

            val posView = appendFloatArray(mb.positions)
            val normView = appendFloatArray(mb.normals)
            val idxView = appendShortArray(mb.indices)

            val posAcc = accessors.length()
            accessors.put(
                JSONObject()
                    .put("bufferView", posView)
                    .put("componentType", 5126) // FLOAT
                    .put("count", mb.positions.size / 3)
                    .put("type", "VEC3")
                    .put("min", JSONArray(listOf(minX, minY, minZ)))
                    .put("max", JSONArray(listOf(maxX, maxY, maxZ)))
            )

            val normAcc = accessors.length()
            accessors.put(
                JSONObject()
                    .put("bufferView", normView)
                    .put("componentType", 5126)
                    .put("count", mb.normals.size / 3)
                    .put("type", "VEC3")
            )

            val idxAcc = accessors.length()
            accessors.put(
                JSONObject()
                    .put("bufferView", idxView)
                    .put("componentType", 5123) // UNSIGNED_SHORT
                    .put("count", mb.indices.size)
                    .put("type", "SCALAR")
            )

            primitives.put(
                JSONObject()
                    .put("attributes", JSONObject().put("POSITION", posAcc).put("NORMAL", normAcc))
                    .put("indices", idxAcc)
                    .put("material", matIdx)
            )
        }

        while (binStream.size % 4 != 0) binStream.add(0)
        val binBytes = ByteArray(binStream.size) { binStream[it] }

        val materialsJson = JSONArray()
        for (m in materials) {
            val pbr = JSONObject()
                .put("baseColorFactor", JSONArray(m.baseColor.toList()))
                .put("metallicFactor", m.metallic.toDouble())
                .put("roughnessFactor", m.roughness.toDouble())
            val matObj = JSONObject()
                .put("name", m.name)
                .put("pbrMetallicRoughness", pbr)
            m.emissive?.let {
                matObj.put("emissiveFactor", JSONArray(it.toList()))
            }
            materialsJson.put(matObj)
        }

        val gltfJson = JSONObject()
            .put("asset", JSONObject().put("version", "2.0").put("generator", "DaiZLauncher"))
            .put("scene", 0)
            .put("scenes", JSONArray().put(JSONObject().put("nodes", JSONArray().put(0))))
            .put("nodes", JSONArray().put(JSONObject().put("mesh", 0).put("name", "TiguanDemo")))
            .put("meshes", JSONArray().put(JSONObject().put("primitives", primitives)))
            .put("materials", materialsJson)
            .put("buffers", JSONArray().put(JSONObject().put("byteLength", binBytes.size)))
            .put("bufferViews", bufferViews)
            .put("accessors", accessors)
            .toString()

        val jsonRaw = gltfJson.toByteArray(Charsets.UTF_8)
        val jsonPadding = (4 - (jsonRaw.size % 4)) % 4
        val jsonChunkLength = jsonRaw.size + jsonPadding
        val totalLength = 12 + 8 + jsonChunkLength + 8 + binBytes.size

        val glb = ByteBuffer.allocateDirect(totalLength).order(ByteOrder.LITTLE_ENDIAN)
        // Header
        glb.putInt(0x46546C67) // glTF
        glb.putInt(2)
        glb.putInt(totalLength)
        // JSON chunk
        glb.putInt(jsonChunkLength)
        glb.putInt(0x4E4F534A) // JSON
        glb.put(jsonRaw)
        repeat(jsonPadding) { glb.put(0x20.toByte()) }
        // BIN chunk
        glb.putInt(binBytes.size)
        glb.putInt(0x004E4942) // BIN
        glb.put(binBytes)
        glb.flip()
        return glb
    }
}
