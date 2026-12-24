# Chakana

Gestor de archivos de dos paneles para macOS, pensado para el AirPort Time Capsule
en las versiones de macOS que ya no traen AFP (macOS 27 en adelante).

Chakana trae su propio cliente AFP. No instala nada en el Time Capsule.

## Seguridad

- Inicio de sesión **SRP**: la contraseña nunca viaja por la red, y el Time Capsule
  tiene que demostrar que también la conoce. Si el servidor no ofrece SRP, Chakana no entra.
- El contenido de los archivos viaja **sin cifrar** (AFP no cifra los datos).
  Úsalo solo en tu red local.
- **Nunca sobrescribe ni borra tus archivos.** Las copias van primero a un nombre
  temporal y solo toman su nombre final cuando están completas (y verificadas, al subir).

## Estado

Paso 1 del plan: herramienta de línea de órdenes para probar la conexión.

```
swift build -c release
.build/release/chakana info 192.168.1.10
.build/release/chakana vols 192.168.1.10
.build/release/chakana ls 192.168.1.10 Data
.build/release/chakana probar 192.168.1.10 Data
```

Requiere las Command Line Tools de Xcode (`xcode-select --install`).

## Créditos

El inicio de sesión SRP sigue la [especificación publicada por Netatalk](https://netatalk.io/spec/SRP_UAM).
