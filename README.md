# Cube Sandbox — hidama

A networked-physics cube sandbox over the hidama authoritative store.

Grab and throw the cubes; ownership/authority ricochets on contact and is arbitrated inside a
strict-serializable commit — the store is the referee, so every client converges on one authoritative state.

A live EntityPacket feed from the live gateway over WebTransport.

- **VR**: open on a WebXR headset (e.g. the Steam Frame's on-device browser) and press **Enter VR** —
  squeeze a controller near a cube to grab, release to throw. On desktop, drag the cubes with the mouse.
