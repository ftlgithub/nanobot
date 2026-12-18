module.exports = {
  apps: [
    {
      // Bundle-relative: PM2 resolves paths from this file's directory.
      // Install: copy the extracted bundle anywhere, then
      //   pm2 start ecosystem.tts.config.js
      name: process.env.TTS_NAME || "nanobot-tts",
      cwd: __dirname + "/service",
      script: "../python/bin/python",
      // Loopback by default; set TTS_HOST=0.0.0.0 (and open the firewall) for
      // LAN access during testing / cross-machine browser extensions.
      args: `-m uvicorn main:app --host ${process.env.TTS_HOST || "127.0.0.1"} --port ${process.env.TTS_PORT || "8081"}`,
      interpreter: "none",
      env: {
        // Offline: model lives in the bundle; never hit the network.
        HF_HOME: __dirname + "/models",
        HF_HUB_OFFLINE: "1",
        TRANSFORMERS_OFFLINE: "1",
        NO_PROXY: "*",
        NANOBOT_TTS_MODEL_DIR: __dirname + "/models/Qwen3-TTS-12Hz-1.7B-CustomVoice",
        NANOBOT_TTS_DEVICE: "cuda",
        // Metax/MACA: MPS mode is required for streams and CUDA graph capture;
        // without it the first capture hangs silently. Pin GPU1 (GPU0 is full).
        MACA_VISIBLE_DEVICES: "1",
        CUDA_VISIBLE_DEVICES: "1",
        MACA_MPS_MODE: "1",
        // MACA user space ships inside the bundle; only the KMD is on the host.
        MACA_PATH: __dirname + "/maca",
        LD_LIBRARY_PATH:
          __dirname + "/maca/lib:" + __dirname + "/maca/lib64:" + __dirname + "/maca/mxgpu_lib",
        // sitecustomize.py in service/ patches transformers 5.15 dynamic cache.
        PYTHONPATH: __dirname + "/service",
      },
      autorestart: true,
      max_restarts: 10,
      min_uptime: "10s",
    },
  ],
};
