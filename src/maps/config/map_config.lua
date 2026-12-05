-- src/maps/config/map_config.lua
-- Configuración centralizada del sistema de mapas

local MapConfig = {}

MapConfig.chunk = {
    size = 64,
    tileSize = 32,
    worldScale = 2.0,
    viewDistance = 3,
    spacing = 0
}

-- Radios desde el centro del chunk propietario, en unidades de chunk.
MapConfig.biomeFootprint = {
    coreRadius = 0.55,
    nebulaRadius = 1.55,
    radius = 2.0,
    beltWidthRatio = 0.72,
    nebulaHaloRadius = 0.65
}

MapConfig.deepSpace = {
    -- Un paso mide √5 chunks. La Explorer de serie recorre unas 188 unidades/s.
    cruise = {span=1.25, fullRadius=0.16, fadeRadius=0.46, jitter=0.035, parallax=0.006},
    fast = {span=16, fullRadius=0.24, fadeRadius=0.40, jitter=0.04, parallax=0.0018},
    fastFadeStart = 1200, fastFadeEnd = 3600, -- Velocidad de cámara en unidades/s.
    warpFadeStart = 29000, warpFadeEnd = 88000,
    companionChance = 0.16,
    interactingPairFraction = 0.45, -- Fracción de las parejas con un encuentro de marea visible.
    interactingBandFraction = 0.10, -- Una variante de la franja del lugar, en ambos planos de viaje.
    isolated = {globular=0.12, jet=0.05, lens=0.022, shellsAmongEllipticals=0.50}
}

-- Configuración de estrellas
MapConfig.stars = {
    maxStarsPerFrame = 6000,
    twinkleEnabled = true,
    enhancedEffects = true,
    sizeScaleGlobal = 0.74,
    catalogueFraction = 0.68, -- Selección fija de estrellas por semilla y chunk.
    groupChance = 0.30, -- Una oportunidad por región de 2 × 2 chunks.
    useInstancedShader = true,
    -- Configuración de twinkle/pulse (bins y velocidades por tipo)
    twinkle = {
        phaseBins = 32,
        pulseBins = 32,
        typeTwinkleSpeed = { [1] = 0.8, [2] = 1.0, [3] = 1.2, [4] = 1.5, [5] = 1.1 },
        typePulseSpeed   = { [1] = 5.0, [2] = 5.2, [3] = 5.5, [4] = 6.0, [5] = 6.5 }
    },
    -- Objetivo de tiempo por frame para ajustar presupuesto dinámicamente
    targetFrameTime = 0.0167,
    budgetMax = 20000,
    budgetIncreaseFactor = 1.05,
    budgetDecreaseFactor = 0.90,
    -- Los planos comparten el mundo y conservan su propia velocidad aparente.
    smallStars = {
        layer1 = {
            showBelowZoom = 2.2, showAboveZoom = 0.2, fadeRange = 0.22,
            densityPerPixel = 0.000040, maxCount = 260,
            sizeMin = 2.6, sizeMax = 3.8, alphaMin = 0.27, alphaMax = 0.53,
            twinkleAmplitude = 0.045, parallaxScale = 0.0525, zoomResponse = 0.10,
            depthRange = {min = 0.60, max = 0.80}, useShaders = true
        },
        layer2 = {
            showBelowZoom = 2.0, showAboveZoom = 0.3, fadeRange = 0.25,
            densityPerPixel = 0.000018, maxCount = 140,
            sizeMin = 3.6, sizeMax = 5.2, alphaMin = 0.34, alphaMax = 0.67,
            twinkleAmplitude = 0.065, parallaxScale = 0.112, zoomResponse = 0.18,
            depthRange = {min = 0.75, max = 0.90}, useShaders = true
        }
    },
    microStars = {
        showBelowZoom = 2.5, fadeRange = 0.3,
        densityPerPixel = 0.000092, maxCount = 600,
        sizeMin = 0.8, sizeMax = 1.2, alphaMin = 0.18, alphaMax = 0.40,
        parallaxScale = 0.0105, zoomResponse = 0.04
    }
}

-- Densidades base balanceadas
MapConfig.density = {
    asteroids = 8,
    nebulae = 5,
    stations = 3,
    wormholes = 3,
    stars = 0.50
}

-- Tipos de objetos
MapConfig.ObjectType = {
    EMPTY = 0,
    ASTEROID_SMALL = 1,
    ASTEROID_MEDIUM = 2,
    ASTEROID_LARGE = 3,
    NEBULA = 4,
    STATION = 5,
    WORMHOLE = 6,
    STAR = 7,
    SPECIAL_FEATURE = 8,
    BIOME_TRANSITION = 9,
    -- Declaración del nuevo objeto especial: entrada a subnivel
    SUBLEVEL_ENTRANCE = 10
}

-- Paleta de colores
MapConfig.colors = {
    asteroids = {
        {0.4, 0.3, 0.2}, {0.3, 0.3, 0.4}, 
        {0.5, 0.4, 0.3}, {0.2, 0.2, 0.3}
    },
    nebulae = {
        {0.8, 0.2, 0.8, 0.3}, {0.2, 0.8, 0.8, 0.3}, 
        {0.8, 0.6, 0.2, 0.3}, {0.2, 0.8, 0.2, 0.3}
    },
    stars = {
        {1.00, 0.87, 0.66, 0.92}, -- Marfil
        {0.57, 0.78, 1.00, 0.92}, -- Azul
        {1.00, 0.66, 0.35, 0.92}, -- Ámbar
        {0.80, 0.58, 1.00, 0.92}, -- Violeta
        {0.52, 0.95, 0.80, 0.92}, -- Menta
        {1.00, 0.55, 0.51, 0.92}  -- Coral
    },
    biomeFeatures = {
        ancient = {0.3, 0.7, 0.5, 0.8},
        radioactive = {0.8, 0.6, 0.2, 0.9},
        gravity = {0.4, 0.2, 0.8, 0.4},
        mega = {0.5, 0.4, 0.3, 1.0}
    }
}

-- NUEVO: configuración de nebulosas (categorías de tamaño)
MapConfig.nebulae = {
    spaced = false, -- Distribución original por bioma; el espaciado es opcional.
    volumetric = true,
    -- Rangos en píxeles base (antes de aplicar worldScale)
    sizeTiers = {
        small     = { min = 80,   max = 220,  weight = 0.58 },
        medium    = { min = 220,  max = 420,  weight = 0.32 },
        large     = { min = 420,  max = 720,  weight = 0.09 },
        gigantic  = { min = 720,  max = 1200, weight = 0.01 }
    },
    -- Factor global para mantener coherencia con lo que tenías (x1.25)
    baseSizeScale = 1.80,
    fieldSizeMultiplierMax = 1.90,
    parallaxSizeThreshold = 220, -- en unidades base, antes de worldScale
    minParallax = 0.50,
    maxSizeMinParallax = 0.85,
    cullRadiusMultiplier = 1.25,
    cullPaddingPx = 50
}

-- Configuración de renderizado
MapConfig.rendering = {
    enhancedEffects = true,
    lodEnabled = true,
    cullingEnabled = true
}

-- Alias explícito para mantener sincronizado el presupuesto de estrellas
MapConfig.rendering.maxStarsPerFrame = MapConfig.stars.maxStarsPerFrame

-- Ajuste de densidad por escala + caps (para no perder rendimiento)
MapConfig.spawn = {
    -- Compensación de densidad por píxel (si duplicas worldScale, el área crece 4x)
    densityScale = (MapConfig.chunk.worldScale or 1) ^ 2,

    -- Límites máximos por chunk (ajusta a tu presupuesto)
    caps = {
        asteroids_per_chunk_max = 420,
        debris_per_chunk_max = 1200,
        microstars_per_chunk_max = 3000,
        stars_per_chunk_max = 1600   -- subido desde 1200
    },

    -- LOD simple (opcional): radios de influencia para spawns pesados
    lod = {
        nearRadius = 800 * (MapConfig.chunk.worldScale or 1),
        farCull   = 3000 * (MapConfig.chunk.worldScale or 1)
    }
}
-- Agregar configuración de culling inteligente
MapConfig.stars.smartCulling = {
    enabled = true,
    -- Distancias de culling por zoom
    zoomThresholds = {
        { zoom = 2.0, cullDistance = 200 },
        { zoom = 1.5, cullDistance = 400 },
        { zoom = 1.0, cullDistance = 800 },
        { zoom = 0.5, cullDistance = 1600 }
    },
    -- Culling por importancia visual
    importanceCulling = {
        enabled = true,
        minImportance = 1.5,  -- Solo renderizar estrellas con importancia >= 1.5
        distanceMultiplier = 2.0
    }
}

-- Configuración del fondo galáctico procedural
MapConfig.galacticBackground = {
    -- Configuración de renderizado
    rendering = {
        enabled = true,
        renderBehindStars = true,  -- Renderizar en la capa más profunda
        fadeWithZoom = false,  -- DESHABILITADO: No aplicar fade a nebulosas durante zoom
        minZoomVisibility = 0.1,
        maxZoomVisibility = 3.0
    },
    
    -- Configuración de performance
    performance = {
        adaptiveQuality = true,
        targetFrameTime = 0.016,  -- 60 FPS
        currentQuality = "medium",
        qualityLevels = {
            low = {
                intensity = 0.3,
                detailLevel = 0.6,
                updateFrequency = 0.1
            },
            medium = {
                intensity = 0.5,
                detailLevel = 0.8,
                updateFrequency = 0.05
            },
            high = {
                intensity = 0.7,
                detailLevel = 1.0,
                updateFrequency = 0.02
            }
        }
    },
    
    -- Configuración visual
    visual = {
        baseIntensity = 0.6,
        detailLevel = 1.0,
        movementSpeed = 0.1,
        colorVariation = 0.3,
        
        -- Paletas de colores predefinidas
        colorPalettes = {
            default = {
                base = {0.05, 0.08, 0.15},
                dust = {0.12, 0.15, 0.25},
                gas = {0.08, 0.12, 0.20},
                nebula = {0.15, 0.10, 0.25}
            },
            warm = {
                base = {0.08, 0.06, 0.12},
                dust = {0.18, 0.12, 0.20},
                gas = {0.15, 0.10, 0.15},
                nebula = {0.20, 0.08, 0.18}
            },
            cold = {
                base = {0.03, 0.06, 0.18},
                dust = {0.08, 0.12, 0.28},
                gas = {0.05, 0.10, 0.25},
                nebula = {0.10, 0.08, 0.30}
            },
            alien = {
                base = {0.06, 0.12, 0.08},
                dust = {0.12, 0.25, 0.15},
                gas = {0.08, 0.20, 0.12},
                nebula = {0.15, 0.25, 0.10}
            }
        },
        
        -- Paleta activa (se puede cambiar dinámicamente)
        activePalette = "default"
    },
    
    -- Configuración de variaciones por semilla
    seedVariation = {
        enabled = true,
        intensityRange = {0.4, 0.8},
        detailRange = {0.8, 1.2},
        speedRange = {0.05, 0.15},
        colorVariationRange = {0.1, 0.5}
    }
}

return MapConfig
