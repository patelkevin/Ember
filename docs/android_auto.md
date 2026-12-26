# Testing Android Auto

Ember exposes its existing `audio_service` `MediaBrowserService` with four top-level folders:

- **Recent** (`recent`) — up to 40 recently played tracks from local history
- **Liked** (`liked`) — saved liked tracks
- **Downloads** (`downloads`) — offline downloaded tracks
- **Playlists** (`playlists`) — user-created local playlists

## How to test with Desktop Head Unit (DHU)
1. Install **Android Auto Desktop Head Unit Emulator** from Android Studio SDK Manager (`extras/google/auto`).
2. On the phone, enable **Developer settings** inside Android Auto (tap version 10×) and enable **Unknown sources**.
3. Start the head unit server in Android Auto, then forward the port:
   ```powershell
   adb forward tcp:5277 tcp:5277
   desktop-head-unit.exe
   ```
4. Launch **Ember** in DHU and verify that **Recent**, **Liked**, **Downloads**, and **Playlists** populate and start playback cleanly.

> **Status:** Code compiles and passes analyzer/tests; not yet verified on a physical car head unit or DHU.
