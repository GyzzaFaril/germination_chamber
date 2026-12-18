import 'dart:async';
import 'package:flutter/material.dart';
import '../../../core/network/rest_screen_poller.dart';
import '../../../core/responsive/responsive_context.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_typography.dart';
import '../../device_control/models/device_mode.dart';
import '../../device_control/widgets/device_fan_painter.dart';
import '../../device_control/services/device_control_controller.dart';
import '../../device_control/widgets/device_control_card.dart';
import '../../device_control/widgets/device_notice_card.dart';
import '../../device_control/widgets/operating_mode_selector.dart';
import '../../devices/services/device_controller.dart';
import '../../devices/widgets/device_selector.dart';
import '../../notifications/widgets/notification_bell_button.dart';
import '../../sensor/services/telemetry_service.dart';
import '../../setpoint/models/setpoint_data.dart';
import '../../setpoint/models/setpoint_v2_validator.dart';
import '../../setpoint/services/setpoint_api_service.dart';
import '../../setpoint/services/setpoint_protection.dart';
import '../../setpoint/widgets/automatic_logic_card.dart';
import '../../setpoint/widgets/discard_confirm_dialog.dart';
import '../../setpoint/widgets/setpoint_card.dart';
import '../../setpoint/widgets/setpoint_stepper_row.dart';
import '../../setpoint/widgets/ventilation_defaults_card.dart';

/// Screen gabungan "Control & Setpoint" (Firmware v2) yang menyatukan konfigurasi
/// Environmental Setpoint v2 dan operasional 3 aktuator aktual (LED Heater,
/// Mist Maker, Shared Fan PWM) dalam satu konteks aktif selectedDevice.
class ControlSetpointScreen extends StatefulWidget {
  final SetpointApiService? setpointApiService;

  const ControlSetpointScreen({super.key, this.setpointApiService});

  @override
  State<ControlSetpointScreen> createState() => _ControlSetpointScreenState();
}

class _ControlSetpointScreenState extends State<ControlSetpointScreen> {
  late final SetpointApiService _apiService;
  RestScreenPoller? _poller;
  int _pollCycleCount = 0;

  // Saved State & Draft State untuk Setpoint
  late SetpointData _savedState;
  late SetpointData _draftState;

  // Status loading, saving, error API, dan validasi input Setpoint
  bool _isLoadingSetpoints = false;
  bool _isSavingSetpoints = false;
  String? _setpointErrorMessage;
  Map<String, String> _validationErrors = const {};

  // Persistent TextEditingControllers (10 parameter Firmware v2)
  late final TextEditingController _tempSetpointController;
  late final TextEditingController _tempUpperController;
  late final TextEditingController _tempLowerController;

  late final TextEditingController _humiditySetpointController;
  late final TextEditingController _humidityUpperController;
  late final TextEditingController _humidityLowerController;

  late final TextEditingController _fanVentilationSpeedController;
  late final TextEditingController _fanCoolingSpeedController;

  late final TextEditingController _mistMaxOnController;
  late final TextEditingController _mistCooldownController;

  // Persistent FocusNodes
  late final FocusNode _tempSetpointFocus;
  late final FocusNode _tempUpperFocus;
  late final FocusNode _tempLowerFocus;

  late final FocusNode _humiditySetpointFocus;
  late final FocusNode _humidityUpperFocus;
  late final FocusNode _humidityLowerFocus;

  late final FocusNode _fanVentilationSpeedFocus;
  late final FocusNode _fanCoolingSpeedFocus;

  late final FocusNode _mistMaxOnFocus;
  late final FocusNode _mistCooldownFocus;

  double _round1(double value) => SetpointV2Validator.round1(value);

  bool get hasValidationErrors => _validationErrors.isNotEmpty;

  bool get hasUnsavedChanges => _draftState != _savedState || hasValidationErrors;

  int get modifiedParametersCount {
    int count = 0;
    if ((_draftState.tempSetpoint - _savedState.tempSetpoint).abs() >= 0.05) count++;
    if ((_draftState.tempUpper - _savedState.tempUpper).abs() >= 0.05) count++;
    if ((_draftState.tempLower - _savedState.tempLower).abs() >= 0.05) count++;
    if (_draftState.humiditySetpoint != _savedState.humiditySetpoint) count++;
    if (_draftState.humidityUpper != _savedState.humidityUpper) count++;
    if (_draftState.humidityLower != _savedState.humidityLower) count++;
    if (_draftState.fanVentilationSpeed != _savedState.fanVentilationSpeed) count++;
    if (_draftState.fanCoolingSpeed != _savedState.fanCoolingSpeed) count++;
    if (_draftState.maxOnDurationSeconds != _savedState.maxOnDurationSeconds) count++;
    if (_draftState.cooldownSeconds != _savedState.cooldownSeconds) count++;
    return count;
  }

  bool get isTempModified =>
      (_draftState.tempSetpoint - _savedState.tempSetpoint).abs() >= 0.05 ||
      (_draftState.tempUpper - _savedState.tempUpper).abs() >= 0.05 ||
      (_draftState.tempLower - _savedState.tempLower).abs() >= 0.05 ||
      _validationErrors.containsKey('tempSetpoint') ||
      _validationErrors.containsKey('tempUpper') ||
      _validationErrors.containsKey('tempLower');

  bool get isHumidityModified =>
      _draftState.humiditySetpoint != _savedState.humiditySetpoint ||
      _draftState.humidityUpper != _savedState.humidityUpper ||
      _draftState.humidityLower != _savedState.humidityLower ||
      _validationErrors.containsKey('humiditySetpoint') ||
      _validationErrors.containsKey('humidityUpper') ||
      _validationErrors.containsKey('humidityLower');

  bool get isVentilasiModified =>
      _draftState.fanVentilationSpeed != _savedState.fanVentilationSpeed ||
      _draftState.fanCoolingSpeed != _savedState.fanCoolingSpeed ||
      _validationErrors.containsKey('fanVentilationSpeed') ||
      _validationErrors.containsKey('fanCoolingSpeed');

  bool get isMistSafetyModified =>
      _draftState.maxOnDurationSeconds != _savedState.maxOnDurationSeconds ||
      _draftState.cooldownSeconds != _savedState.cooldownSeconds ||
      _validationErrors.containsKey('maxOnDurationSeconds') ||
      _validationErrors.containsKey('cooldownSeconds');

  @override
  void initState() {
    super.initState();
    _apiService = widget.setpointApiService ?? SetpointProtection.apiService;

    final currentKey = DeviceController.instance.selectedSlaveKey;
    _savedState = SetpointProtection.getCacheForSlave(currentKey);
    _draftState = _savedState;

    _initControllersAndFocus();

    SetpointProtection.register(
      hasUnsavedChanges: () => hasUnsavedChanges,
      onDiscard: _discardChanges,
      onSave: _saveChangesSilently,
    );

    DeviceController.instance.addListener(_handleDeviceChanged);
    DeviceControlController.instance.addListener(_handleControlStateChanged);

    WidgetsBinding.instance.addPostFrameCallback((_) {
      _loadActuators();
      _fetchServerSetpoints(currentKey);
    });

    _poller = RestScreenPoller(
      interval: const Duration(seconds: 5),
      isEnabled: () =>
          mounted &&
          (widget.setpointApiService != null ||
              DeviceControlController.instance.apiService != null),
      onPoll: _pollControlAndSetpoint,
    )..start();
  }

  Future<void> _pollControlAndSetpoint() async {
    if (!mounted) return;
    _pollCycleCount++;
    final slaveKey = DeviceController.instance.selectedSlaveKey;

    if (DeviceControlController.instance.apiService != null) {
      await DeviceControlController.instance
          .fetchActuators(slaveKey, silent: true);
    }
    if (!mounted) return;

    // Sinkronkan setpoint setiap 10 detik HANYA bila operator tidak sedang mengedit draft yang belum disimpan
    if (_pollCycleCount % 2 == 0 &&
        !hasUnsavedChanges &&
        !_isSavingSetpoints &&
        !_isLoadingSetpoints) {
      await _fetchServerSetpoints(slaveKey, silent: true);
    }
  }

  void _loadActuators() {
    final slaveKey = DeviceController.instance.selectedSlaveKey;
    DeviceControlController.instance.fetchActuators(slaveKey);
  }

  Future<void> _fetchServerSetpoints(
    String slaveKey, {
    bool silent = false,
  }) async {
    if (!mounted) return;
    if (!silent) {
      setState(() {
        _isLoadingSetpoints = true;
        _setpointErrorMessage = null;
      });
    }

    final result = await _apiService.fetchSetpoints(slaveKey);

    if (!mounted) return;
    if (slaveKey != DeviceController.instance.selectedSlaveKey) return;
    if (silent && hasUnsavedChanges) return;

    result.when(
      success: (data) {
        setState(() {
          _isLoadingSetpoints = false;
          if (!silent) {
            _setpointErrorMessage = null;
          }
          _savedState = data;
          _draftState = data;
          _validationErrors = const {};
          SetpointProtection.updateCacheForSlave(slaveKey, data);
          _updateControllersFromState();
        });
      },
      failure: (message, statusCode) {
        if (!silent) {
          setState(() {
            _isLoadingSetpoints = false;
            _setpointErrorMessage = message;
          });
        }
      },
    );
  }

  void _handleDeviceChanged() {
    if (!mounted) return;
    final newKey = DeviceController.instance.selectedSlaveKey;
    _loadActuators();
    setState(() {
      _savedState = SetpointProtection.getCacheForSlave(newKey);
      _draftState = _savedState;
      _validationErrors = const {};
      _setpointErrorMessage = null;
      _updateControllersFromState();
    });
    _fetchServerSetpoints(newKey);
  }

  void _handleControlStateChanged() {
    if (!mounted) return;
    setState(() {});
  }

  void _updateControllersFromState() {
    _tempSetpointController.text = _draftState.tempSetpoint.toStringAsFixed(1);
    _tempUpperController.text = _draftState.tempUpper.toStringAsFixed(1);
    _tempLowerController.text = _draftState.tempLower.toStringAsFixed(1);

    _humiditySetpointController.text = _draftState.humiditySetpoint.toString();
    _humidityUpperController.text = _draftState.humidityUpper.toString();
    _humidityLowerController.text = _draftState.humidityLower.toString();

    _fanVentilationSpeedController.text = _draftState.fanVentilationSpeed.toString();
    _fanCoolingSpeedController.text = _draftState.fanCoolingSpeed.toString();

    _mistMaxOnController.text = _draftState.maxOnDurationSeconds.toString();
    _mistCooldownController.text = _draftState.cooldownSeconds.toString();
  }

  void _initControllersAndFocus() {
    _tempSetpointController =
        TextEditingController(text: _draftState.tempSetpoint.toStringAsFixed(1));
    _tempUpperController =
        TextEditingController(text: _draftState.tempUpper.toStringAsFixed(1));
    _tempLowerController =
        TextEditingController(text: _draftState.tempLower.toStringAsFixed(1));

    _humiditySetpointController =
        TextEditingController(text: _draftState.humiditySetpoint.toString());
    _humidityUpperController =
        TextEditingController(text: _draftState.humidityUpper.toString());
    _humidityLowerController =
        TextEditingController(text: _draftState.humidityLower.toString());

    _fanVentilationSpeedController =
        TextEditingController(text: _draftState.fanVentilationSpeed.toString());
    _fanCoolingSpeedController =
        TextEditingController(text: _draftState.fanCoolingSpeed.toString());

    _mistMaxOnController =
        TextEditingController(text: _draftState.maxOnDurationSeconds.toString());
    _mistCooldownController =
        TextEditingController(text: _draftState.cooldownSeconds.toString());

    _tempSetpointFocus = FocusNode();
    _tempUpperFocus = FocusNode();
    _tempLowerFocus = FocusNode();

    _humiditySetpointFocus = FocusNode();
    _humidityUpperFocus = FocusNode();
    _humidityLowerFocus = FocusNode();

    _fanVentilationSpeedFocus = FocusNode();
    _fanCoolingSpeedFocus = FocusNode();

    _mistMaxOnFocus = FocusNode();
    _mistCooldownFocus = FocusNode();

    _attachFocusListener(_tempSetpointFocus, _tempSetpointController);
    _attachFocusListener(_tempUpperFocus, _tempUpperController);
    _attachFocusListener(_tempLowerFocus, _tempLowerController);

    _attachFocusListener(_humiditySetpointFocus, _humiditySetpointController);
    _attachFocusListener(_humidityUpperFocus, _humidityUpperController);
    _attachFocusListener(_humidityLowerFocus, _humidityLowerController);

    _attachFocusListener(
        _fanVentilationSpeedFocus, _fanVentilationSpeedController);
    _attachFocusListener(_fanCoolingSpeedFocus, _fanCoolingSpeedController);

    _attachFocusListener(_mistMaxOnFocus, _mistMaxOnController);
    _attachFocusListener(_mistCooldownFocus, _mistCooldownController);
  }

  void _attachFocusListener(FocusNode node, TextEditingController controller) {
    node.addListener(() {
      if (!node.hasFocus) {
        _validateAndSyncFromInputs(formatValidFields: true);
      } else {
        controller.selection = TextSelection(
          baseOffset: 0,
          extentOffset: controller.text.length,
        );
      }
    });
  }

  @override
  void dispose() {
    _poller?.dispose();
    SetpointProtection.unregister();
    DeviceController.instance.removeListener(_handleDeviceChanged);
    DeviceControlController.instance.removeListener(_handleControlStateChanged);

    _tempSetpointController.dispose();
    _tempUpperController.dispose();
    _tempLowerController.dispose();

    _humiditySetpointController.dispose();
    _humidityUpperController.dispose();
    _humidityLowerController.dispose();

    _fanVentilationSpeedController.dispose();
    _fanCoolingSpeedController.dispose();

    _mistMaxOnController.dispose();
    _mistCooldownController.dispose();

    _tempSetpointFocus.dispose();
    _tempUpperFocus.dispose();
    _tempLowerFocus.dispose();

    _humiditySetpointFocus.dispose();
    _humidityUpperFocus.dispose();
    _humidityLowerFocus.dispose();

    _fanVentilationSpeedFocus.dispose();
    _fanCoolingSpeedFocus.dispose();

    _mistMaxOnFocus.dispose();
    _mistCooldownFocus.dispose();

    super.dispose();
  }

  /// Validates all 10 raw text fields WITHOUT silently clamping invalid values.
  SetpointValidationResult _validateAndSyncFromInputs({
    bool formatValidFields = false,
  }) {
    final result = SetpointV2Validator.validateRaw(
      tempSetpointRaw: _tempSetpointController.text,
      tempLowerRaw: _tempLowerController.text,
      tempUpperRaw: _tempUpperController.text,
      humiditySetpointRaw: _humiditySetpointController.text,
      humidityLowerRaw: _humidityLowerController.text,
      humidityUpperRaw: _humidityUpperController.text,
      fanVentilationSpeedRaw: _fanVentilationSpeedController.text,
      fanCoolingSpeedRaw: _fanCoolingSpeedController.text,
      maxOnDurationSecondsRaw: _mistMaxOnController.text,
      cooldownSecondsRaw: _mistCooldownController.text,
    );

    setState(() {
      _validationErrors = result.fieldErrors;
      _draftState = _draftState.copyWith(
        tempSetpoint: !result.fieldErrors.containsKey('tempSetpoint') &&
                result.tempSetpoint != null
            ? result.tempSetpoint
            : _draftState.tempSetpoint,
        tempLower: !result.fieldErrors.containsKey('tempLower') &&
                result.tempLower != null
            ? result.tempLower
            : _draftState.tempLower,
        tempUpper: !result.fieldErrors.containsKey('tempUpper') &&
                result.tempUpper != null
            ? result.tempUpper
            : _draftState.tempUpper,
        humiditySetpoint: !result.fieldErrors.containsKey('humiditySetpoint') &&
                result.humiditySetpoint != null
            ? result.humiditySetpoint
            : _draftState.humiditySetpoint,
        humidityLower: !result.fieldErrors.containsKey('humidityLower') &&
                result.humidityLower != null
            ? result.humidityLower
            : _draftState.humidityLower,
        humidityUpper: !result.fieldErrors.containsKey('humidityUpper') &&
                result.humidityUpper != null
            ? result.humidityUpper
            : _draftState.humidityUpper,
        fanVentilationSpeed:
            !result.fieldErrors.containsKey('fanVentilationSpeed') &&
                    result.fanVentilationSpeed != null
                ? result.fanVentilationSpeed
                : _draftState.fanVentilationSpeed,
        fanCoolingSpeed: !result.fieldErrors.containsKey('fanCoolingSpeed') &&
                result.fanCoolingSpeed != null
            ? result.fanCoolingSpeed
            : _draftState.fanCoolingSpeed,
        maxOnDurationSeconds:
            !result.fieldErrors.containsKey('maxOnDurationSeconds') &&
                    result.maxOnDurationSeconds != null
                ? result.maxOnDurationSeconds
                : _draftState.maxOnDurationSeconds,
        cooldownSeconds: !result.fieldErrors.containsKey('cooldownSeconds') &&
                result.cooldownSeconds != null
            ? result.cooldownSeconds
            : _draftState.cooldownSeconds,
      );
    });

    if (formatValidFields && result.isValid) {
      _updateControllersFromState();
    }

    return result;
  }

  // --- Stepper Handlers ---

  void _applyStepperUpdate(SetpointData nextState) {
    setState(() {
      _draftState = nextState;
      _updateControllersFromState();
      _validationErrors = const {};
    });
  }

  void _decreaseTempSetpoint() {
    final next = _round1(_draftState.tempSetpoint - 0.1);
    if (next >= _draftState.tempLower) {
      _applyStepperUpdate(_draftState.copyWith(tempSetpoint: next));
    }
  }

  void _increaseTempSetpoint() {
    final next = _round1(_draftState.tempSetpoint + 0.1);
    if (next <= _draftState.tempUpper) {
      _applyStepperUpdate(_draftState.copyWith(tempSetpoint: next));
    }
  }

  void _decreaseTempUpper() {
    final next = _round1(_draftState.tempUpper - 0.1);
    if (next >= _draftState.tempSetpoint) {
      _applyStepperUpdate(_draftState.copyWith(tempUpper: next));
    }
  }

  void _increaseTempUpper() {
    final next = _round1(_draftState.tempUpper + 0.1);
    if (next <= SetpointV2Validator.maxTemp) {
      _applyStepperUpdate(_draftState.copyWith(tempUpper: next));
    }
  }

  void _decreaseTempLower() {
    final next = _round1(_draftState.tempLower - 0.1);
    if (next >= SetpointV2Validator.minTemp) {
      _applyStepperUpdate(_draftState.copyWith(tempLower: next));
    }
  }

  void _increaseTempLower() {
    final next = _round1(_draftState.tempLower + 0.1);
    if (next <= _draftState.tempSetpoint) {
      _applyStepperUpdate(_draftState.copyWith(tempLower: next));
    }
  }

  void _decreaseHumiditySetpoint() {
    final next = _draftState.humiditySetpoint - 1;
    if (next >= _draftState.humidityLower) {
      _applyStepperUpdate(_draftState.copyWith(humiditySetpoint: next));
    }
  }

  void _increaseHumiditySetpoint() {
    final next = _draftState.humiditySetpoint + 1;
    if (next <= _draftState.humidityUpper) {
      _applyStepperUpdate(_draftState.copyWith(humiditySetpoint: next));
    }
  }

  void _decreaseHumidityUpper() {
    final next = _draftState.humidityUpper - 1;
    if (next >= _draftState.humiditySetpoint) {
      _applyStepperUpdate(_draftState.copyWith(humidityUpper: next));
    }
  }

  void _increaseHumidityUpper() {
    final next = _draftState.humidityUpper + 1;
    if (next <= SetpointV2Validator.maxHumidity) {
      _applyStepperUpdate(_draftState.copyWith(humidityUpper: next));
    }
  }

  void _decreaseHumidityLower() {
    final next = _draftState.humidityLower - 1;
    if (next >= SetpointV2Validator.minHumidity) {
      _applyStepperUpdate(_draftState.copyWith(humidityLower: next));
    }
  }

  void _increaseHumidityLower() {
    final next = _draftState.humidityLower + 1;
    if (next <= _draftState.humiditySetpoint) {
      _applyStepperUpdate(_draftState.copyWith(humidityLower: next));
    }
  }

  void _decreaseFanVentilationSpeed() {
    final next = _draftState.fanVentilationSpeed - 5;
    if (next >= SetpointV2Validator.minFanSpeed) {
      _applyStepperUpdate(_draftState.copyWith(fanVentilationSpeed: next));
    }
  }

  void _increaseFanVentilationSpeed() {
    final next = _draftState.fanVentilationSpeed + 5;
    if (next <= _draftState.fanCoolingSpeed) {
      _applyStepperUpdate(_draftState.copyWith(fanVentilationSpeed: next));
    }
  }

  void _decreaseFanCoolingSpeed() {
    final next = _draftState.fanCoolingSpeed - 5;
    if (next >= _draftState.fanVentilationSpeed) {
      _applyStepperUpdate(_draftState.copyWith(fanCoolingSpeed: next));
    }
  }

  void _increaseFanCoolingSpeed() {
    final next = _draftState.fanCoolingSpeed + 5;
    if (next <= SetpointV2Validator.maxFanSpeed) {
      _applyStepperUpdate(_draftState.copyWith(fanCoolingSpeed: next));
    }
  }

  void _decreaseMistMaxOn() {
    final next = _draftState.maxOnDurationSeconds - 5;
    if (next >= SetpointV2Validator.minMistMaxOnSeconds) {
      _applyStepperUpdate(_draftState.copyWith(maxOnDurationSeconds: next));
    }
  }

  void _increaseMistMaxOn() {
    final next = _draftState.maxOnDurationSeconds + 5;
    if (next <= SetpointV2Validator.maxMistMaxOnSeconds) {
      _applyStepperUpdate(_draftState.copyWith(maxOnDurationSeconds: next));
    }
  }

  void _decreaseMistCooldown() {
    final next = _draftState.cooldownSeconds - 5;
    if (next >= SetpointV2Validator.minMistCooldownSeconds) {
      _applyStepperUpdate(_draftState.copyWith(cooldownSeconds: next));
    }
  }

  void _increaseMistCooldown() {
    final next = _draftState.cooldownSeconds + 5;
    if (next <= SetpointV2Validator.maxMistCooldownSeconds) {
      _applyStepperUpdate(_draftState.copyWith(cooldownSeconds: next));
    }
  }

  // --- Discard Changes Handler ---
  Future<void> _promptDiscardChanges() async {
    final confirmed = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => const DiscardConfirmDialog(),
    );

    if (confirmed == true && mounted) {
      _discardChanges();
    }
  }

  void _discardChanges() {
    FocusScope.of(context).unfocus();

    setState(() {
      _draftState = _savedState;
      _validationErrors = const {};
      _setpointErrorMessage = null;
      _updateControllersFromState();
    });
  }

  // --- Save Changes Handlers ---
  void _saveChangesSilently() {
    final validation = _validateAndSyncFromInputs();
    if (!validation.isValid) return;

    final currentKey = DeviceController.instance.selectedSlaveKey;
    final diff = _draftState.diff(_savedState);
    if (diff.isNotEmpty) {
      unawaited(_apiService.updateSetpoints(currentKey, diff));
    }
    _savedState = _draftState;
    SetpointProtection.updateCacheForSlave(currentKey, _savedState);
  }

  Future<void> _saveChanges() async {
    FocusScope.of(context).unfocus();

    final validation = _validateAndSyncFromInputs(formatValidFields: true);
    if (!validation.isValid) {
      ScaffoldMessenger.of(context).clearSnackBars();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(validation.errorMessages.first),
          backgroundColor: AppColors.error,
          duration: const Duration(seconds: 3),
        ),
      );
      return;
    }

    final currentKey = DeviceController.instance.selectedSlaveKey;
    final diff = _draftState.diff(_savedState);

    if (diff.isEmpty) {
      ScaffoldMessenger.of(context).clearSnackBars();
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Tidak ada perubahan setpoint untuk disimpan'),
          duration: Duration(seconds: 2),
        ),
      );
      return;
    }

    setState(() {
      _isSavingSetpoints = true;
      _setpointErrorMessage = null;
    });

    final result = await _apiService.updateSetpoints(currentKey, diff);

    if (!mounted) return;

    setState(() {
      _isSavingSetpoints = false;
    });

    result.when(
      success: (serverData) {
        setState(() {
          _savedState = serverData;
          _draftState = serverData;
          _validationErrors = const {};
          SetpointProtection.updateCacheForSlave(currentKey, serverData);
          _updateControllersFromState();
        });

        ScaffoldMessenger.of(context).clearSnackBars();
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Setpoint changes applied successfully'),
            backgroundColor: AppColors.primary,
            duration: Duration(seconds: 2),
          ),
        );
      },
      failure: (message, statusCode) {
        setState(() {
          _setpointErrorMessage = 'Gagal menyimpan setpoint: $message';
        });
        ScaffoldMessenger.of(context).clearSnackBars();
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Gagal menyimpan setpoint: $message'),
            backgroundColor: AppColors.error,
            duration: const Duration(seconds: 4),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDesktop = context.isDesktop;
    final slaveKey = DeviceController.instance.selectedSlaveKey;
    final slave = DeviceController.instance.selectedSlave;
    final controlState =
        DeviceControlController.instance.getStateForSlave(slaveKey);

    return PopScope(
      canPop: !hasUnsavedChanges,
      onPopInvokedWithResult: (didPop, result) async {
        if (didPop) return;
        final proceed = await SetpointProtection.confirmNavigation(context);
        if (proceed && context.mounted) {
          Navigator.of(context).pop();
        }
      },
      child: Scaffold(
        backgroundColor: const Color(0xFFF8FAFC),
        body: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _buildHeader(context),
              const Divider(
                height: 1,
                thickness: 1,
                color: AppColors.lightBorder,
              ),
              Padding(
                padding: EdgeInsets.symmetric(
                  horizontal: isDesktop ? 28.0 : 16.0,
                  vertical: isDesktop ? 22.0 : 16.0,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // ==========================================
                    // SECTION 1: ENVIRONMENTAL SETPOINT (v2)
                    // ==========================================
                    _buildSectionHeader(
                      title: 'Environmental Setpoint',
                      subtitle:
                          'Configure environmental targets, shared fan speed, and mist safety limits',
                      icon: Icons.thermostat_outlined,
                    ),

                    const SizedBox(height: 16),

                    if (_isLoadingSetpoints || _isSavingSetpoints)
                      const Padding(
                        padding: EdgeInsets.only(bottom: 12),
                        child: LinearProgressIndicator(
                          minHeight: 3,
                          backgroundColor: Color(0xFFE2E8F0),
                          valueColor: AlwaysStoppedAnimation<Color>(
                            AppColors.primary,
                          ),
                        ),
                      ),

                    if (_setpointErrorMessage != null)
                      Container(
                        key: const Key('setpoint_error_banner'),
                        margin: const EdgeInsets.only(bottom: 12),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 10,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFFFEF2F2),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: const Color(0xFFFCA5A5)),
                        ),
                        child: Row(
                          children: [
                            const Icon(
                              Icons.error_outline_rounded,
                              color: Color(0xFFDC2626),
                              size: 18,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                _setpointErrorMessage!,
                                style: const TextStyle(
                                  fontSize: 12.5,
                                  color: Color(0xFFB91C1C),
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ),
                            IconButton(
                              icon: const Icon(
                                Icons.refresh_rounded,
                                color: Color(0xFFB91C1C),
                                size: 18,
                              ),
                              tooltip: 'Coba Lagi',
                              onPressed: () => _fetchServerSetpoints(
                                DeviceController.instance.selectedSlaveKey,
                              ),
                            ),
                          ],
                        ),
                      ),

                    if (hasValidationErrors) _buildValidationBanner(),

                    LayoutBuilder(
                      builder: (context, constraints) {
                        if (constraints.maxWidth >= 1050) {
                          return _buildDesktopSetpointLayout();
                        } else if (constraints.maxWidth >= 680) {
                          return _buildTabletSetpointLayout();
                        } else {
                          return _buildMobileSetpointLayout();
                        }
                      },
                    ),

                    const SizedBox(height: 18),

                    const AutomaticLogicCard(),

                    const SizedBox(height: 28),
                    const Divider(
                      height: 1,
                      thickness: 1,
                      color: AppColors.lightBorder,
                    ),
                    const SizedBox(height: 24),

                    // ==========================================
                    // SECTION 2: DEVICE CONTROL (Firmware v2)
                    // ==========================================
                    _buildSectionHeader(
                      title: 'Device Control',
                      subtitle:
                          'Directly monitor and manage actual prototype actuators (LED Heater, Mist Maker, Shared Fan)',
                      icon: Icons.settings_input_component_rounded,
                    ),

                    const SizedBox(height: 16),

                    if (controlState.isLoading)
                      const Padding(
                        padding: EdgeInsets.only(bottom: 12),
                        child: LinearProgressIndicator(
                          minHeight: 3,
                          backgroundColor: Color(0xFFE2E8F0),
                          valueColor: AlwaysStoppedAnimation<Color>(
                            AppColors.primary,
                          ),
                        ),
                      ),

                    if ((controlState.physicalOutputsEnabled ??
                            DeviceController
                                .instance
                                .selectedSlave
                                .controller
                                ?.physicalOutputsEnabled) ==
                        false)
                      Container(
                        key: const Key('control_dry_run_banner'),
                        margin: const EdgeInsets.only(bottom: 12),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 10,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFFFFFBEB),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: const Color(0xFFFDE68A)),
                        ),
                        child: const Row(
                          children: [
                            Icon(
                              Icons.shield_outlined,
                              color: Color(0xFFD97706),
                              size: 18,
                            ),
                            SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                'DRY-RUN — PHYSICAL OUTPUTS DISABLED: Perintah manual hanya memperbarui target memori ESP32; relay & fan fisik tetap OFF/0%.',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: Color(0xFFB45309),
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),

                    if (controlState.errorMessage != null)
                      Container(
                        key: const Key('actuator_error_banner'),
                        margin: const EdgeInsets.only(bottom: 12),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 10,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFFFEF2F2),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: const Color(0xFFFCA5A5)),
                        ),
                        child: Row(
                          children: [
                            const Icon(
                              Icons.error_outline_rounded,
                              color: Color(0xFFDC2626),
                              size: 18,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                controlState.errorMessage!,
                                style: const TextStyle(
                                  fontSize: 12.5,
                                  color: Color(0xFFB91C1C),
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),

                    if (controlState.isDelivered == true &&
                        controlState.deliveryStatus != null)
                      Container(
                        key: const Key('actuator_delivery_banner'),
                        margin: const EdgeInsets.only(bottom: 12),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 10,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF0FDF4),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: const Color(0xFFBBF7D0)),
                        ),
                        child: Row(
                          children: [
                            const Icon(
                              Icons.check_circle_outline_rounded,
                              color: Color(0xFF16A34A),
                              size: 18,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                '${controlState.deliveryStatus!} • Telemetry firmware: ${controlState.lastFeedbackReported != null ? "Tercatat (${controlState.lastFeedbackReported!.toLocal().toIso8601String().substring(11, 19)})" : "Menunggu laporan"}',
                                style: const TextStyle(
                                  fontSize: 12,
                                  color: Color(0xFF15803D),
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),

                    if (controlState.isDelivered == false &&
                        controlState.deliveryStatus != null)
                      Container(
                        key: const Key('actuator_warning_banner'),
                        margin: const EdgeInsets.only(bottom: 12),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 10,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFFFFFBEB),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: const Color(0xFFFDE68A)),
                        ),
                        child: Row(
                          children: [
                            const Icon(
                              Icons.warning_amber_rounded,
                              color: Color(0xFFD97706),
                              size: 18,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                controlState.deliveryStatus!,
                                style: const TextStyle(
                                  fontSize: 12.5,
                                  color: Color(0xFF92400E),
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),

                    // Panel Status Integrasi Jalur Kontrol Aktuator (Firmware v2)
                    Container(
                      key: const Key('actuator_integration_status_panel'),
                      margin: const EdgeInsets.only(bottom: 14),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 10,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF8FAFC),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: const Color(0xFFE2E8F0)),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              const Icon(
                                Icons.info_outline_rounded,
                                size: 15,
                                color: Color(0xFF64748B),
                              ),
                              const SizedBox(width: 6),
                              Expanded(
                                child: Text(
                                  'Status Jalur Kontrol Aktuator (${slave.displayName})',
                                  style: const TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                    color: Color(0xFF334155),
                                  ),
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 8,
                            runSpacing: 6,
                            children: [
                              _buildStatusChip(
                                label: 'Perintah Target',
                                value: controlState.isLoading
                                    ? 'Menyimpan...'
                                    : 'Tersimpan (MySQL)',
                                isSuccess: !controlState.isLoading,
                              ),
                              _buildStatusChip(
                                label: 'Broker MQTT',
                                value: controlState.isDelivered == false
                                    ? 'Belum Terkirim'
                                    : (controlState.isDelivered == true
                                        ? 'Terpublikasi'
                                        : 'Siap Kirim'),
                                isSuccess: controlState.isDelivered != false,
                              ),
                              _buildStatusChip(
                                label: 'Telemetry ESP32',
                                value: controlState.lastFeedbackReported != null
                                    ? 'Diterima'
                                    : 'Menunggu',
                                isSuccess:
                                    controlState.lastFeedbackReported != null,
                              ),
                              _buildStatusChip(
                                label: 'Command ACK',
                                value: _commandStatusLabel(
                                  controlState.lastCommandStatus,
                                ),
                                isSuccess:
                                    controlState.lastCommandStatus == 'APPLIED',
                                isError: controlState.lastCommandStatus ==
                                        'REJECTED' ||
                                    controlState.lastCommandStatus ==
                                        'FAILED' ||
                                    controlState.lastCommandStatus == 'TIMEOUT',
                                isNeutral:
                                    controlState.lastCommandStatus == null,
                              ),
                              _buildStatusChip(
                                label: 'Controller',
                                value: controlState.safetyOverride
                                    ? 'SAFETY OVERRIDE'
                                    : (controlState.controllerState ??
                                        'NORMAL'),
                                isSuccess: !controlState.safetyOverride &&
                                    controlState.controllerState != null,
                                isError: controlState.safetyOverride,
                                isNeutral: !controlState.safetyOverride &&
                                    controlState.controllerState == null,
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),

                    // Global Shortcut Operating Mode Selector (Set All AUTO / Set All MANUAL)
                    OperatingModeSelector(
                      isAllAuto: controlState.isAllAuto,
                      isAllManual: controlState.isAllManual,
                      modeSyncStatus: controlState.modeSyncStatus,
                      modeSyncError: controlState.modeSyncError,
                      onSetAllAuto: () => DeviceControlController.instance
                          .setOperatingMode(slaveKey, DeviceMode.auto),
                      onSetAllManual: () => DeviceControlController.instance
                          .setOperatingMode(slaveKey, DeviceMode.manual),
                    ),

                    const SizedBox(height: 16),

                    // 1. LED Heater (Relay CH2 — GPIO 27, Independent AUTO/MANUAL)
                    DeviceControlCard(
                      key: const Key('actuator_card_led_heater'),
                      title: 'LED Heater',
                      description:
                          'Temp control (GPIO 27) • Actual: ${controlState.ledHeaterFeedback == null ? ((controlState.physicalOutputsEnabled ?? slave.controller?.physicalOutputsEnabled) == false ? "OFF (Dry-Run)" : "Unreported") : (controlState.ledHeaterFeedback! ? "ON" : "OFF")}${controlState.requestedLedHeater != null ? " • Requested: ${controlState.requestedLedHeater! ? "ON" : "OFF"}" : ""} • Target: ${controlState.ledHeaterOn ? "ON" : "OFF"}${controlState.safetyOverride ? " • Safety Override" : ""}',
                      isLamp: true,
                      isAutoMode: controlState.ledHeaterMode == DeviceMode.auto,
                      statusText: controlState.actualLedHeaterStatusText(
                        allowMockCommandFallback:
                            TelemetryService.isMockDataSource &&
                                DeviceControlController.instance.apiService ==
                                    null &&
                                controlState.lastFeedbackReported == null &&
                                (controlState.physicalOutputsEnabled ??
                                        slave.controller
                                            ?.physicalOutputsEnabled) ==
                                    null,
                      ),
                      controlType: DeviceControlType.toggle,
                      isOn: controlState.ledHeaterOn,
                      onModeToggle: (isAuto) {
                        DeviceControlController.instance.setLedHeaterMode(
                          slaveKey,
                          isAuto ? DeviceMode.auto : DeviceMode.manual,
                        );
                      },
                      onToggleChanged: (val) {
                        DeviceControlController.instance
                            .setLedHeater(slaveKey, val);
                      },
                    ),

                    const SizedBox(height: 12),

                    // 2. Mist Maker (Relay CH1 — GPIO 26, Independent AUTO/MANUAL)
                    DeviceControlCard(
                      key: const Key('actuator_card_mist_maker'),
                      title: 'Mist Maker',
                      description:
                          'Humidity control (GPIO 26) • Actual: ${controlState.mistMakerFeedback == null ? ((controlState.physicalOutputsEnabled ?? slave.controller?.physicalOutputsEnabled) == false ? "OFF (Dry-Run)" : "Unreported") : (controlState.mistMakerFeedback! ? "ON" : "OFF")}${controlState.requestedMistMaker != null ? " • Requested: ${controlState.requestedMistMaker! ? "ON" : "OFF"}" : ""} • Target: ${controlState.mistMakerOn ? "ON" : "OFF"} • Max ON: ${_savedState.maxOnDurationSeconds}s • Cooldown: ${(controlState.mistCooldownRemainingSec ?? 0) > 0 ? "${controlState.mistCooldownRemainingSec}s rem" : "${_savedState.cooldownSeconds}s"}${controlState.safetyOverride ? " • Safety Override" : ""}',
                      isMistMaker: true,
                      isAutoMode: controlState.mistMakerMode == DeviceMode.auto,
                      statusText: controlState.actualMistMakerStatusText(
                        allowMockCommandFallback:
                            TelemetryService.isMockDataSource &&
                                DeviceControlController.instance.apiService ==
                                    null &&
                                controlState.lastFeedbackReported == null &&
                                (controlState.physicalOutputsEnabled ??
                                        slave.controller
                                            ?.physicalOutputsEnabled) ==
                                    null,
                      ),
                      controlType: DeviceControlType.toggle,
                      isOn: controlState.mistMakerOn,
                      onModeToggle: (isAuto) {
                        DeviceControlController.instance.setMistMakerMode(
                          slaveKey,
                          isAuto ? DeviceMode.auto : DeviceMode.manual,
                        );
                      },
                      onToggleChanged: (val) {
                        DeviceControlController.instance
                            .setMistMaker(slaveKey, val);
                      },
                    ),

                    const SizedBox(height: 12),

                    // 3. Fan Group (Single PWM — GPIO 18, Independent AUTO/MANUAL, AUTO->MANUAL = 0%)
                    DeviceControlCard(
                      key: const Key('actuator_card_fan_group'),
                      title: 'Fan',
                      description:
                          'Fan Group • Single PWM 0–100% (GPIO 18) • Actual: ${controlState.fanSpeedFeedback == null ? ((controlState.physicalOutputsEnabled ?? slave.controller?.physicalOutputsEnabled) == false ? "0 % (Dry-Run)" : "Unreported") : "${controlState.fanSpeedFeedback} %"}${controlState.requestedFanSpeed != null ? " • Requested: ${controlState.requestedFanSpeed} %" : ""} • Target: ${controlState.fanSpeed} % • State: ${controlState.controllerState ?? "NORMAL"}${controlState.safetyOverride ? " • Safety Override" : ""}',
                      isMistMaker: false,
                      isAutoMode: controlState.fanMode == DeviceMode.auto,
                      statusText: controlState.actualFanSpeedStatusText(
                        allowMockCommandFallback:
                            TelemetryService.isMockDataSource &&
                                DeviceControlController.instance.apiService ==
                                    null &&
                                controlState.lastFeedbackReported == null &&
                                (controlState.physicalOutputsEnabled ??
                                        slave.controller
                                            ?.physicalOutputsEnabled) ==
                                    null,
                      ),
                      controlType: DeviceControlType.slider,
                      fanSpeed: controlState.fanSpeed,
                      onModeToggle: (isAuto) {
                        DeviceControlController.instance.setFanMode(
                          slaveKey,
                          isAuto ? DeviceMode.auto : DeviceMode.manual,
                        );
                      },
                      onFanSpeedChanged: (val) {
                        DeviceControlController.instance
                            .setFanSpeed(slaveKey, val);
                      },
                    ),

                    const SizedBox(height: 14),

                    const DeviceNoticeCard(),
                  ],
                ),
              ),
            ],
          ),
        ),
        bottomNavigationBar:
            hasUnsavedChanges ? _buildStickyActionBar(isDesktop) : null,
      ),
    );
  }

  String _commandStatusLabel(String? status) {
    switch (status) {
      case 'PENDING':
        return 'Menunggu ACK...';
      case 'APPLIED':
        return 'Diterapkan (APPLIED)';
      case 'REJECTED':
        return 'Ditolak (REJECTED)';
      case 'FAILED':
        return 'Gagal Kirim (FAILED)';
      case 'TIMEOUT':
        return 'Timeout ACK';
      default:
        return 'Siap';
    }
  }

  Widget _buildValidationBanner() {
    final messages = _validationErrors.values.toList(growable: false);
    return Container(
      key: const Key('setpoint_validation_error_banner'),
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: const Color(0xFFFEF2F2),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: const Color(0xFFFCA5A5)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Padding(
            padding: EdgeInsets.only(top: 1),
            child: Icon(
              Icons.warning_amber_rounded,
              color: Color(0xFFDC2626),
              size: 18,
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Perbaiki nilai setpoint yang tidak valid sebelum menyimpan:',
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: Color(0xFF991B1B),
                  ),
                ),
                const SizedBox(height: 4),
                for (final msg in messages)
                  Text(
                    '• $msg',
                    style: const TextStyle(
                      fontSize: 12,
                      color: Color(0xFFB91C1C),
                      fontWeight: FontWeight.w500,
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildStatusChip({
    required String label,
    required String value,
    bool isSuccess = false,
    bool isError = false,
    bool isNeutral = false,
  }) {
    final Color bg = isError
        ? const Color(0xFFFEF2F2)
        : (isNeutral
            ? const Color(0xFFF1F5F9)
            : (isSuccess ? const Color(0xFFF0FDF4) : const Color(0xFFFFFBEB)));
    final Color border = isError
        ? const Color(0xFFFCA5A5)
        : (isNeutral
            ? const Color(0xFFCBD5E1)
            : (isSuccess ? const Color(0xFFBBF7D0) : const Color(0xFFFDE68A)));
    final Color text = isError
        ? const Color(0xFFB91C1C)
        : (isNeutral
            ? const Color(0xFF475569)
            : (isSuccess ? const Color(0xFF166534) : const Color(0xFF92400E)));

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: border, width: 1),
      ),
      child: RichText(
        text: TextSpan(
          style: const TextStyle(fontSize: 11),
          children: [
            TextSpan(
              text: '$label: ',
              style: TextStyle(
                color: text.withValues(alpha: 0.8),
                fontWeight: FontWeight.w500,
              ),
            ),
            TextSpan(
              text: value,
              style: TextStyle(
                color: text,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSectionHeader({
    required String title,
    required String subtitle,
    required IconData icon,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(icon, size: 20, color: AppColors.primary),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                title,
                style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                  color: AppColors.lightTextPrimary,
                  letterSpacing: -0.3,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 3),
        Text(
          subtitle,
          style: AppTypography.bodySmall.copyWith(
            color: AppColors.lightTextSecondary,
            fontSize: 12,
          ),
        ),
      ],
    );
  }

  Widget _buildHeader(BuildContext context) {
    final isDesktop = context.isDesktop;

    return Container(
      color: Colors.white,
      padding: EdgeInsets.symmetric(
        horizontal: isDesktop ? 28.0 : 16.0,
        vertical: isDesktop ? 18.0 : 14.0,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: isDesktop ? 10 : 8,
                      runSpacing: 6,
                      children: [
                        Text(
                          'Control & Setpoint',
                          style: TextStyle(
                            fontSize: isDesktop ? 24 : 20,
                            fontWeight: FontWeight.w700,
                            color: AppColors.lightTextPrimary,
                            letterSpacing: -0.5,
                          ),
                        ),
                        ListenableBuilder(
                          listenable: DeviceController.instance,
                          builder: (context, _) {
                            final slave =
                                DeviceController.instance.selectedSlave;
                            return Container(
                              key: const Key(
                                'active_device_badge_control_setpoint',
                              ),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 3,
                              ),
                              decoration: BoxDecoration(
                                color: const Color(0xFFF1F5F9),
                                borderRadius: BorderRadius.circular(6),
                                border: Border.all(
                                  color: const Color(0xFFE2E8F0),
                                ),
                              ),
                              child: SizedBox(
                                key: const Key(
                                  'active_device_badge_device_control',
                                ),
                                child: Container(
                                  key: const Key('active_device_badge_setpoint'),
                                  child: Text(
                                    slave.displayName,
                                    style: const TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                      color: AppColors.primary,
                                    ),
                                  ),
                                ),
                              ),
                            );
                          },
                        ),
                        if (hasUnsavedChanges)
                          Container(
                            key: const Key('unsaved_changes_header_indicator'),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: hasValidationErrors
                                  ? const Color(0xFFFEF2F2)
                                  : const Color(0xFFF0FDF4),
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color: hasValidationErrors
                                    ? const Color(0xFFFCA5A5)
                                    : const Color(0xFFBBF7D0),
                                width: 1.0,
                              ),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.circle,
                                  size: 7,
                                  color: hasValidationErrors
                                      ? const Color(0xFFDC2626)
                                      : AppColors.primary,
                                ),
                                const SizedBox(width: 5),
                                Flexible(
                                  child: Text(
                                    hasValidationErrors
                                        ? 'Invalid input'
                                        : (modifiedParametersCount > 0
                                            ? 'Unsaved changes · $modifiedParametersCount'
                                            : 'Unsaved changes'),
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w600,
                                      color: hasValidationErrors
                                          ? const Color(0xFFDC2626)
                                          : AppColors.primary,
                                    ),
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              ],
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 3),
                    Text(
                      'Configure environmental targets and device operation',
                      style: AppTypography.bodySmall.copyWith(
                        color: AppColors.lightTextSecondary,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Row(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  if (isDesktop) ...[
                    const DeviceSelector(compact: true),
                    const SizedBox(width: 14),
                    const NotificationBellButton(),
                    const SizedBox(width: 16),
                  ],
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(
                        '14:32',
                        style: TextStyle(
                          fontSize: isDesktop ? 20 : 16,
                          fontWeight: FontWeight.w700,
                          color: AppColors.primary,
                          letterSpacing: -0.5,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '26 Apr 2025',
                        style: AppTypography.bodySmall.copyWith(
                          color: AppColors.lightTextSecondary,
                          fontSize: 11,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ],
          ),
          if (!isDesktop) ...[
            const SizedBox(height: 12),
            const DeviceSelector(compact: true, width: double.infinity),
          ],
        ],
      ),
    );
  }

  Widget _buildStickyActionBar(bool isDesktop) {
    final canApply = !_isSavingSetpoints && !hasValidationErrors;

    return LayoutBuilder(
      builder: (context, constraints) {
        final isCompact = constraints.maxWidth < 850;
        final statusLabel = hasValidationErrors
            ? 'Fix validation errors before applying'
            : (modifiedParametersCount > 0
                ? 'Unsaved changes ($modifiedParametersCount)'
                : 'Unsaved changes');

        if (isCompact) {
          return Container(
            key: const Key('setpoint_sticky_action_bar'),
            width: double.infinity,
            padding: const EdgeInsets.symmetric(
              horizontal: 16.0,
              vertical: 12.0,
            ),
            decoration: BoxDecoration(
              color: Colors.white,
              border: const Border(
                top: BorderSide(color: AppColors.lightBorder, width: 1.0),
              ),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.04),
                  offset: const Offset(0, -3),
                  blurRadius: 8,
                ),
              ],
            ),
            child: SafeArea(
              top: false,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Icon(
                        hasValidationErrors
                            ? Icons.error_outline
                            : Icons.info_outline,
                        size: 18,
                        color: hasValidationErrors
                            ? const Color(0xFFDC2626)
                            : AppColors.primary,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          statusLabel,
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: hasValidationErrors
                                ? const Color(0xFFB91C1C)
                                : AppColors.lightTextPrimary,
                          ),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton(
                          key: const Key('action_bar_discard_btn'),
                          onPressed: _promptDiscardChanges,
                          style: OutlinedButton.styleFrom(
                            foregroundColor: AppColors.lightTextPrimary,
                            backgroundColor: Colors.white,
                            side: const BorderSide(
                              color: Color(0xFFCBD5E1),
                              width: 1.0,
                            ),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 10,
                            ),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(6),
                            ),
                          ),
                          child: const Text(
                            'Discard changes',
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: ElevatedButton(
                          key: const Key('action_bar_apply_btn'),
                          onPressed: canApply ? _saveChanges : null,
                          style: ElevatedButton.styleFrom(
                            backgroundColor: AppColors.primary,
                            foregroundColor: Colors.white,
                            elevation: 0,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 10,
                            ),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(6),
                            ),
                          ),
                          child: _isSavingSetpoints
                              ? const SizedBox(
                                  width: 16,
                                  height: 16,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: Colors.white,
                                  ),
                                )
                              : const Text(
                                  'Apply changes',
                                  style: TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w600,
                                  ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          );
        }

        return Container(
          key: const Key('setpoint_sticky_action_bar'),
          width: double.infinity,
          padding: const EdgeInsets.symmetric(
            horizontal: 28.0,
            vertical: 14.0,
          ),
          decoration: BoxDecoration(
            color: Colors.white,
            border: const Border(
              top: BorderSide(color: AppColors.lightBorder, width: 1.0),
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.04),
                offset: const Offset(0, -3),
                blurRadius: 8,
              ),
            ],
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      hasValidationErrors
                          ? Icons.error_outline
                          : Icons.info_outline,
                      size: 18,
                      color: hasValidationErrors
                          ? const Color(0xFFDC2626)
                          : AppColors.primary,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        statusLabel,
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w600,
                          color: hasValidationErrors
                              ? const Color(0xFFB91C1C)
                              : AppColors.lightTextPrimary,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  OutlinedButton(
                    key: const Key('action_bar_discard_btn'),
                    onPressed: _promptDiscardChanges,
                    style: OutlinedButton.styleFrom(
                      foregroundColor: AppColors.lightTextPrimary,
                      backgroundColor: Colors.white,
                      side: const BorderSide(
                        color: Color(0xFFCBD5E1),
                        width: 1.0,
                      ),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 18,
                        vertical: 12,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(6),
                      ),
                    ),
                    child: const Text(
                      'Discard changes',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  ElevatedButton(
                    key: const Key('action_bar_apply_btn'),
                    onPressed: canApply ? _saveChanges : null,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.primary,
                      foregroundColor: Colors.white,
                      elevation: 0,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 22,
                        vertical: 12,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(6),
                      ),
                    ),
                    child: _isSavingSetpoints
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                        : const Text(
                            'Apply changes',
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }

  /// Susunan 3 Kolom Desktop untuk Setpoint v2
  Widget _buildDesktopSetpointLayout() {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          flex: 1,
          child: Column(
            children: [
              _buildTemperatureCard(),
              const SizedBox(height: 18),
              _buildVentilasiCard(),
            ],
          ),
        ),
        const SizedBox(width: 18),
        Expanded(
          flex: 1,
          child: Column(
            children: [
              _buildKelembapanCard(),
              const SizedBox(height: 18),
              _buildMistMakerSafetyCard(),
            ],
          ),
        ),
        const SizedBox(width: 18),
        Expanded(
          flex: 1,
          child: _buildVentilationDefaultsCard(),
        ),
      ],
    );
  }

  /// Susunan 2 Kolom Tablet (680px <= width < 1050px)
  Widget _buildTabletSetpointLayout() {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          flex: 1,
          child: Column(
            children: [
              _buildTemperatureCard(),
              const SizedBox(height: 18),
              _buildVentilasiCard(),
              const SizedBox(height: 18),
              _buildVentilationDefaultsCard(),
            ],
          ),
        ),
        const SizedBox(width: 18),
        Expanded(
          flex: 1,
          child: Column(
            children: [
              _buildKelembapanCard(),
              const SizedBox(height: 18),
              _buildMistMakerSafetyCard(),
            ],
          ),
        ),
      ],
    );
  }

  /// Susunan 1 Kolom Mobile (< 680px)
  Widget _buildMobileSetpointLayout() {
    return Column(
      children: [
        _buildTemperatureCard(),
        const SizedBox(height: 14),
        _buildKelembapanCard(),
        const SizedBox(height: 14),
        _buildVentilasiCard(),
        const SizedBox(height: 14),
        _buildMistMakerSafetyCard(),
        const SizedBox(height: 14),
        _buildVentilationDefaultsCard(),
      ],
    );
  }

  // ==========================================
  // FIRMWARE V2 SETPOINT CARD BUILDERS
  // ==========================================

  Widget _buildTemperatureCard() {
    return SetpointCard(
      isModified: isTempModified,
      iconWidget: const Icon(
        Icons.thermostat_outlined,
        size: 24,
        color: AppColors.lightTextPrimary,
      ),
      title: 'Temperature',
      children: [
        SetpointStepperRow(
          label: 'Setpoint',
          controller: _tempSetpointController,
          focusNode: _tempSetpointFocus,
          unit: '°C',
          isDecimal: true,
          errorText: _validationErrors['tempSetpoint'],
          onChanged: (_) => _validateAndSyncFromInputs(),
          onSubmitted: (_) => _validateAndSyncFromInputs(formatValidFields: true),
          onDecrement: !hasValidationErrors &&
                  _round1(_draftState.tempSetpoint - 0.1) >=
                      _draftState.tempLower
              ? _decreaseTempSetpoint
              : null,
          onIncrement: !hasValidationErrors &&
                  _round1(_draftState.tempSetpoint + 0.1) <=
                      _draftState.tempUpper
              ? _increaseTempSetpoint
              : null,
          decKey: const Key('temp_setpoint_dec'),
          incKey: const Key('temp_setpoint_inc'),
          valKey: const Key('temp_setpoint_val'),
          inputKey: const Key('temp_setpoint_input'),
        ),
        SetpointStepperRow(
          label: 'Batas Atas',
          controller: _tempUpperController,
          focusNode: _tempUpperFocus,
          unit: '°C',
          isDecimal: true,
          errorText: _validationErrors['tempUpper'],
          onChanged: (_) => _validateAndSyncFromInputs(),
          onSubmitted: (_) => _validateAndSyncFromInputs(formatValidFields: true),
          onDecrement: !hasValidationErrors &&
                  _round1(_draftState.tempUpper - 0.1) >=
                      _draftState.tempSetpoint
              ? _decreaseTempUpper
              : null,
          onIncrement: !hasValidationErrors &&
                  _round1(_draftState.tempUpper + 0.1) <=
                      SetpointV2Validator.maxTemp
              ? _increaseTempUpper
              : null,
          decKey: const Key('temp_upper_dec'),
          incKey: const Key('temp_upper_inc'),
          valKey: const Key('temp_upper_val'),
          inputKey: const Key('temp_upper_input'),
        ),
        SetpointStepperRow(
          label: 'Batas Bawah',
          controller: _tempLowerController,
          focusNode: _tempLowerFocus,
          unit: '°C',
          isDecimal: true,
          errorText: _validationErrors['tempLower'],
          onChanged: (_) => _validateAndSyncFromInputs(),
          onSubmitted: (_) => _validateAndSyncFromInputs(formatValidFields: true),
          onDecrement: !hasValidationErrors &&
                  _round1(_draftState.tempLower - 0.1) >=
                      SetpointV2Validator.minTemp
              ? _decreaseTempLower
              : null,
          onIncrement: !hasValidationErrors &&
                  _round1(_draftState.tempLower + 0.1) <=
                      _draftState.tempSetpoint
              ? _increaseTempLower
              : null,
          decKey: const Key('temp_lower_dec'),
          incKey: const Key('temp_lower_inc'),
          valKey: const Key('temp_lower_val'),
          inputKey: const Key('temp_lower_input'),
        ),
      ],
    );
  }

  Widget _buildKelembapanCard() {
    return SetpointCard(
      isModified: isHumidityModified,
      iconWidget: const Icon(
        Icons.water_drop,
        size: 24,
        color: AppColors.primary,
      ),
      title: 'Kelembapan',
      children: [
        SetpointStepperRow(
          label: 'Setpoint',
          controller: _humiditySetpointController,
          focusNode: _humiditySetpointFocus,
          unit: '%RH',
          errorText: _validationErrors['humiditySetpoint'],
          onChanged: (_) => _validateAndSyncFromInputs(),
          onSubmitted: (_) => _validateAndSyncFromInputs(formatValidFields: true),
          onDecrement: !hasValidationErrors &&
                  _draftState.humiditySetpoint - 1 >= _draftState.humidityLower
              ? _decreaseHumiditySetpoint
              : null,
          onIncrement: !hasValidationErrors &&
                  _draftState.humiditySetpoint + 1 <= _draftState.humidityUpper
              ? _increaseHumiditySetpoint
              : null,
          decKey: const Key('humidity_setpoint_dec'),
          incKey: const Key('humidity_setpoint_inc'),
          valKey: const Key('humidity_setpoint_val'),
          inputKey: const Key('humidity_setpoint_input'),
        ),
        SetpointStepperRow(
          label: 'Batas Atas',
          controller: _humidityUpperController,
          focusNode: _humidityUpperFocus,
          unit: '%RH',
          errorText: _validationErrors['humidityUpper'],
          onChanged: (_) => _validateAndSyncFromInputs(),
          onSubmitted: (_) => _validateAndSyncFromInputs(formatValidFields: true),
          onDecrement: !hasValidationErrors &&
                  _draftState.humidityUpper - 1 >= _draftState.humiditySetpoint
              ? _decreaseHumidityUpper
              : null,
          onIncrement: !hasValidationErrors &&
                  _draftState.humidityUpper + 1 <=
                      SetpointV2Validator.maxHumidity
              ? _increaseHumidityUpper
              : null,
          decKey: const Key('humidity_upper_dec'),
          incKey: const Key('humidity_upper_inc'),
          valKey: const Key('humidity_upper_val'),
          inputKey: const Key('humidity_upper_input'),
        ),
        SetpointStepperRow(
          label: 'Batas Bawah',
          controller: _humidityLowerController,
          focusNode: _humidityLowerFocus,
          unit: '%RH',
          errorText: _validationErrors['humidityLower'],
          onChanged: (_) => _validateAndSyncFromInputs(),
          onSubmitted: (_) => _validateAndSyncFromInputs(formatValidFields: true),
          onDecrement: !hasValidationErrors &&
                  _draftState.humidityLower - 1 >=
                      SetpointV2Validator.minHumidity
              ? _decreaseHumidityLower
              : null,
          onIncrement: !hasValidationErrors &&
                  _draftState.humidityLower + 1 <= _draftState.humiditySetpoint
              ? _increaseHumidityLower
              : null,
          decKey: const Key('humidity_lower_dec'),
          incKey: const Key('humidity_lower_inc'),
          valKey: const Key('humidity_lower_val'),
          inputKey: const Key('humidity_lower_input'),
        ),
      ],
    );
  }

  Widget _buildVentilasiCard() {
    return SetpointCard(
      isModified: isVentilasiModified,
      iconWidget: const SizedBox(
        width: 24,
        height: 24,
        child: CustomPaint(
          painter: DeviceFanPainter(color: AppColors.lightTextPrimary),
        ),
      ),
      title: 'Ventilasi (Kipas)',
      children: [
        SetpointStepperRow(
          label: 'Ventilation\nSpeed',
          controller: _fanVentilationSpeedController,
          focusNode: _fanVentilationSpeedFocus,
          unit: '%',
          isDecimal: false,
          errorText: _validationErrors['fanVentilationSpeed'],
          onChanged: (_) => _validateAndSyncFromInputs(),
          onSubmitted: (_) => _validateAndSyncFromInputs(formatValidFields: true),
          onDecrement: !hasValidationErrors &&
                  _draftState.fanVentilationSpeed - 5 >=
                      SetpointV2Validator.minFanSpeed
              ? _decreaseFanVentilationSpeed
              : null,
          onIncrement: !hasValidationErrors &&
                  _draftState.fanVentilationSpeed + 5 <=
                      _draftState.fanCoolingSpeed
              ? _increaseFanVentilationSpeed
              : null,
          decKey: const Key('fan_ventilation_speed_dec'),
          incKey: const Key('fan_ventilation_speed_inc'),
          valKey: const Key('fan_ventilation_speed_val'),
          inputKey: const Key('fan_ventilation_speed_input'),
        ),
        SetpointStepperRow(
          label: 'Cooling\nSpeed',
          controller: _fanCoolingSpeedController,
          focusNode: _fanCoolingSpeedFocus,
          unit: '%',
          isDecimal: false,
          errorText: _validationErrors['fanCoolingSpeed'],
          onChanged: (_) => _validateAndSyncFromInputs(),
          onSubmitted: (_) => _validateAndSyncFromInputs(formatValidFields: true),
          onDecrement: !hasValidationErrors &&
                  _draftState.fanCoolingSpeed - 5 >=
                      _draftState.fanVentilationSpeed
              ? _decreaseFanCoolingSpeed
              : null,
          onIncrement: !hasValidationErrors &&
                  _draftState.fanCoolingSpeed + 5 <=
                      SetpointV2Validator.maxFanSpeed
              ? _increaseFanCoolingSpeed
              : null,
          decKey: const Key('fan_cooling_speed_dec'),
          incKey: const Key('fan_cooling_speed_inc'),
          valKey: const Key('fan_cooling_speed_val'),
          inputKey: const Key('fan_cooling_speed_input'),
        ),
      ],
    );
  }

  Widget _buildMistMakerSafetyCard() {
    return SetpointCard(
      isModified: isMistSafetyModified,
      iconWidget: const Icon(
        Icons.shield_outlined,
        size: 24,
        color: AppColors.primary,
      ),
      title: 'Mist Maker Safety',
      children: [
        SetpointStepperRow(
          label: 'Max ON\nDuration',
          controller: _mistMaxOnController,
          focusNode: _mistMaxOnFocus,
          unit: 's',
          isDecimal: false,
          errorText: _validationErrors['maxOnDurationSeconds'],
          onChanged: (_) => _validateAndSyncFromInputs(),
          onSubmitted: (_) => _validateAndSyncFromInputs(formatValidFields: true),
          onDecrement: !hasValidationErrors &&
                  _draftState.maxOnDurationSeconds - 5 >=
                      SetpointV2Validator.minMistMaxOnSeconds
              ? _decreaseMistMaxOn
              : null,
          onIncrement: !hasValidationErrors &&
                  _draftState.maxOnDurationSeconds + 5 <=
                      SetpointV2Validator.maxMistMaxOnSeconds
              ? _increaseMistMaxOn
              : null,
          decKey: const Key('mist_max_on_dec'),
          incKey: const Key('mist_max_on_inc'),
          valKey: const Key('mist_max_on_val'),
          inputKey: const Key('mist_max_on_input'),
        ),
        SetpointStepperRow(
          label: 'Cooldown\nDuration',
          controller: _mistCooldownController,
          focusNode: _mistCooldownFocus,
          unit: 's',
          isDecimal: false,
          errorText: _validationErrors['cooldownSeconds'],
          onChanged: (_) => _validateAndSyncFromInputs(),
          onSubmitted: (_) => _validateAndSyncFromInputs(formatValidFields: true),
          onDecrement: !hasValidationErrors &&
                  _draftState.cooldownSeconds - 5 >=
                      SetpointV2Validator.minMistCooldownSeconds
              ? _decreaseMistCooldown
              : null,
          onIncrement: !hasValidationErrors &&
                  _draftState.cooldownSeconds + 5 <=
                      SetpointV2Validator.maxMistCooldownSeconds
              ? _increaseMistCooldown
              : null,
          decKey: const Key('mist_cooldown_dec'),
          incKey: const Key('mist_cooldown_inc'),
          valKey: const Key('mist_cooldown_val'),
          inputKey: const Key('mist_cooldown_input'),
        ),
      ],
    );
  }

  Widget _buildVentilationDefaultsCard() {
    return VentilationDefaultsCard(
      fanVentilationSpeed: _savedState.fanVentilationSpeed,
      fanCoolingSpeed: _savedState.fanCoolingSpeed,
      maxOnDurationSeconds: _savedState.maxOnDurationSeconds,
      cooldownSeconds: _savedState.cooldownSeconds,
    );
  }
}
