# =============================================================================
# Configuración de PSScriptAnalyzer para ShareFix (la usa .github/workflows/analisis.yml)
# -----------------------------------------------------------------------------
# Se analizan errores y advertencias. Solo se excluyen dos reglas, cada una con
# su motivo. PSUseShouldProcessForStateChangingFunctions NO se excluye a
# propósito: queda como alarma por si algún día se agrega una función que cambie
# el sistema sin pasar por la vista previa. Las funciones de la ventana que solo
# arman controles la suprimen una por una, con su justificación en el código.
# =============================================================================
@{
    Severity     = @('Error', 'Warning')

    ExcludeRules = @(
        # Falsas alarmas de Pester en tests/: las variables se asignan en BeforeAll
        # y se usan en otros bloques (It, AfterAll), y el analizador no lo ve.
        # El workflow vuelve a aplicar esta regla fuera de tests/ (modules/ y
        # ShareFix.ps1), así que en el código de la app sigue activa.
        'PSUseDeclaredVarsMoreThanAssignments',

        # Solo estilo: pide sustantivos en singular (por ejemplo Update-BotonesDeshacer).
        # No afecta cómo funciona nada; los nombres en plural son más claros en español.
        'PSUseSingularNouns'
    )
}
