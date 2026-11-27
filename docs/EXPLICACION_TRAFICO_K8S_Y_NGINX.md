# 🌐 Guía Clara: Tráfico Web, Ingress y Nginx en Kubernetes

Esta guía explica en detalle cómo viaja el tráfico entre el navegador, el Frontend y el Backend en Kubernetes, qué rol cumple Nginx y por qué ocurrieron los errores anteriores.

---

## 💡 1. La Gran Confusión: Hay DOS "Nginx" distintos

En este proyecto intervienen **dos componentes diferentes** que usan la tecnología Nginx, pero cumplen funciones totalmente distintas:

```
                  ┌────────────────────────────────────────────────────────┐
                  │                    CLÚSTER KUBERNETES                  │
                  │                                                        │
Navegador         │  ┌────────────────────┐      ┌──────────────────────┐  │
(Tu Mac)  ───────►│  │ Ingress Controller │─────►│ Pod Frontend         │  │
Puerto 80         │  │ (Nginx #2: ROUTER) │      │ (Nginx #1: SERVIDOR) │  │
                  │  └─────────┬──────────┘      └──────────────────────┘  │
                  │            │                 ┌──────────────────────┐  │
                  │            └────────────────►│ Pod Backend          │  │
                  │                              │ (Node.js Express)    │  │
                  │                              └──────────────────────┘  │
                  └────────────────────────────────────────────────────────┘
```

| Componente | ¿Dónde vive? | ¿Qué hace realmente? | Metáfora |
|---|---|---|---|
| **Nginx #1: Servidor Web del Frontend** | Dentro del contenedor de cada Pod de Frontend | Entrega archivos estáticos (`index.html`, `main.js`, `style.css`) al navegador que los solicita. | El **bibliotecario** que te pasa los folletos impresos cuando se los pides. |
| **Nginx #2: Ingress Controller** | En el namespace `ingress-nginx` del clúster | Escucha las peticiones que llegan desde fuera del clúster (puerto 80) y decide a qué Servicio interno desviarlas según la URL (`/` o `/api`). | El **recepcionista en la puerta del edificio** que te dice: *"¿Vienes a la tienda? Piso 1. ¿Vienes a administración? Piso 2"*. |

---

## 🧠 2. Cómo funciona realmente una aplicación React (Frontend)

Para entender el tráfico, hay que recordar un principio clave de desarrollo web:

> **El código de React NO corre dentro de Kubernetes.**  
> React corre en la memoria RAM de tu navegador (Chrome, Safari, etc.) en tu computadora.

1. El pod del Frontend solo almacena los archivos estáticos generados por `npm run build` (`dist/index.html`, `dist/assets/index.js`).
2. Cuando entras a `http://localhost`, tu navegador descarga esos archivos.
3. Una vez descargados, **tu navegador** ejecuta el JavaScript, dibuja la pantalla y genera los botones.
4. Cuando pulsas *"Iniciar sesión"*, **tu navegador** envía una petición HTTP (`fetch` o `axios`) hacia la URL del backend.

---

## 🚦 3. Flujo del Tráfico Paso a Paso

Veamos las dos peticiones que ocurren cuando usas la app:

### Petición A: Descargar la página web (Frontend)

```mermaid
sequenceDiagram
    autonumber
    actor Usuario as Navegador (Mac)
    participant Ingress as Ingress Nginx Controller (:80)
    participant SvcFront as Service: recipe-frontend-service
    participant PodFront as Pod Frontend (Nginx #1)

    Usuario->>Ingress: GET http://localhost/
    Note over Ingress: Revisa la regla:<br/>"/" va a recipe-frontend-service
    Ingress->>SvcFront: Envia tráfico al puerto 3000
    SvcFront->>PodFront: Balancea a uno de los Pods activos
    PodFront-->>Usuario: Responde con index.html + archivos JS/CSS
    Note over Usuario: El navegador ejecuta React<br/>y dibuja la interfaz en pantalla
```

---

### Petición B: Hacer Login o Pedir Recetas (API Backend)

```mermaid
sequenceDiagram
    autonumber
    actor Usuario as Navegador (código React)
    participant Ingress as Ingress Nginx Controller (:80)
    participant SvcBack as Service: recipe-backend-service
    participant PodBack as Pod Backend (Node.js :3001)
    participant DB as Supabase (PostgreSQL)

    Usuario->>Ingress: POST http://localhost/api/auth/login
    Note over Ingress: Revisa la regla:<br/>"/api" va a recipe-backend-service
    Ingress->>SvcBack: Envia tráfico al puerto 3001
    SvcBack->>PodBack: Balancea a uno de los Pods de Backend
    PodBack->>DB: Consulta credenciales del usuario
    DB-->>PodBack: Datos correctos
    PodBack-->>Usuario: Responde con Token JWT en JSON
```

---

## 🔍 4. ¿Por qué falló antes? (Autopsia de los errores)

### Error 1: `CrashLoopBackOff` en el Frontend
En el archivo `app/frontend/nginx.conf` original teníamos esta línea:
```nginx
location /api/ {
    proxy_pass http://backend:3001;
}
```
* **¿Qué pasó?** Nginx dentro del contenedor intentó conectarse a una máquina llamada `backend`.
* **El problema:** En Kubernetes no existe ninguna máquina ni servicio llamado `backend` (el servicio se llama `recipe-backend-service`). Al no poder resolver ese nombre en el DNS, Nginx se negó a arrancar y el pod murió en bucle.
* **La corrección:** Esa directiva se borró de `nginx.conf`. El pod de Frontend **no tiene por qué hacer de puente hacia el backend**; esa tarea le corresponde al **Ingress Controller**.

---

### Error 2: `OOMKilled` (Out Of Memory)
* **¿Qué pasó?** Kubernetes le aplicó *"muerte súbita"* al pod porque consumió más memoria de la permitida.
* **El motivo:** Cuando se ejecuta Node.js (con Vite dev server), el compilador en memoria puede consumir fácilmente 300MB a 400MB durante el arranque. Si el límite en el YAML era de `256Mi`, Kubernetes mata el proceso automáticamente.
* **La corrección:** En producción con Nginx, el consumo es de apenas 15MB. Si se corre la versión de desarrollo con Node.js, el límite debe elevarse a `512Mi` o `768Mi`.

---

### Error 3: `ERR_EMPTY_RESPONSE` en el navegador
* **¿Qué pasó?** Abrías `http://localhost/` y el navegador decía que la conexión se cerró sin respuesta.
* **El motivo:** El Ingress Controller (puerto 80) estaba funcionando bien, pero cuando intentó entregarle la petición al Frontend, descubrió que **todos los pods de Frontend estaban muertos** (`0/1 CrashLoopBackOff`). Como no había nadie para responder, cerró la conexión.

---

## ⚖️ 5. Comparativa: Modo Desarrollo vs. Modo Producción

| Característica | Modo Desarrollo (`dev`) | Modo Producción (`prod`) |
|---|---|---|
| **¿Quién corre en el Frontend?** | Node.js ejecutando `vite` | Nginx sirviendo archivos ya compilados (`dist/`) |
| **Recarga en caliente (HMR)** | ✅ Sí, cambias código y se actualiza al instante | ❌ No, el código está compilado y fijo |
| **Consumo de memoria RAM** | ~350 MB - 500 MB | ~15 MB - 25 MB |
| **Velocidad de respuesta** | Media (compila en caliente) | Máxima (archivos estáticos puros) |
| **Herramienta ideal** | `docker compose up` | Kubernetes con Ingress |

---

## 🎯 6. Resumen en una frase

> **El Ingress Controller recibe todas las visitas en el puerto 80:**  
> Si pides páginas web (`/`), te envía a **Nginx del Frontend** para entregarte los archivos de React.  
> Si pides datos (`/api`), te envía a **Node.js del Backend** para consultar la base de datos.
