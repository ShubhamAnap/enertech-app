import 'dart:io';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../data/friendly_errors.dart';
import '../data/catalogue_repository.dart';
import '../data/customer_profile_repository.dart';
import '../data/customer_requests_repository.dart';
import '../theme/app_theme.dart';

class WarrantyAmcScreen extends StatelessWidget {
  const WarrantyAmcScreen({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Warranty & AMC')),
    body: SafeArea(
      child: ListView(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 28),
        children: [
          const Text(
            'Choose what you need. We will use your product details to review the request.',
            style: TextStyle(color: AppColors.muted, fontSize: 13, height: 1.5),
          ),
          const SizedBox(height: 16),
          _Choice(
            icon: Icons.verified_outlined,
            title: 'Register warranty',
            subtitle: 'Register your purchase and attach a product photo',
            onTap: () => Navigator.push(
              context,
              MaterialPageRoute<void>(
                builder: (_) => const _RequestForm(isWarranty: true),
              ),
            ),
          ),
          const SizedBox(height: 10),
          _Choice(
            icon: Icons.handyman_outlined,
            title: 'Request an AMC',
            subtitle: 'Share equipment and installation details for review',
            onTap: () => Navigator.push(
              context,
              MaterialPageRoute<void>(
                builder: (_) => const _RequestForm(isWarranty: false),
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

class _Choice extends StatelessWidget {
  const _Choice({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });
  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Card(
    child: ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      leading: Icon(icon, color: AppColors.blue, size: 26),
      title: Text(
        title,
        style: const TextStyle(
          color: AppColors.ink,
          fontWeight: FontWeight.w700,
          fontSize: 15,
        ),
      ),
      subtitle: Padding(
        padding: const EdgeInsets.only(top: 4),
        child: Text(
          subtitle,
          style: const TextStyle(color: AppColors.muted, fontSize: 12),
        ),
      ),
      trailing: const Icon(Icons.chevron_right_rounded, color: AppColors.muted),
      onTap: onTap,
    ),
  );
}

class _RequestForm extends StatefulWidget {
  const _RequestForm({required this.isWarranty});
  final bool isWarranty;

  @override
  State<_RequestForm> createState() => _RequestFormState();
}

class _RequestFormState extends State<_RequestForm> {
  static const _fallbackProductTypes = [
    'Solar Hybrid Inverter',
    'Solar Grid Inverter',
    'Battery Energy Storage System',
    'Industrial Inverter',
    'Industrial UPS',
    'Online UPS',
    'Static Frequency Converter',
    'Servo Voltage Stabilizer',
    'Battery Charger',
    'Others',
  ];

  final _formKey = GlobalKey<FormState>();
  final _picker = ImagePicker();
  final _name = TextEditingController();
  final _email = TextEditingController();
  final _mobile = TextEditingController();
  final _model = TextEditingController();
  final _serial = TextEditingController();
  final _location = TextEditingController();
  final _message = TextEditingController();
  final _comments = TextEditingController();
  List<String> _productTypes = _fallbackProductTypes;
  String? _productType = _fallbackProductTypes.first;
  DateTime? _purchaseDate;
  DateTime? _installationDate;
  XFile? _photo;
  String? _purchaseDateError;
  String? _photoError;
  String? _error;
  String? _progressLabel;
  bool _termsAccepted = false;
  bool _working = false;
  final Map<String, String> _uploadedUrlsByPath = {};

  bool get _isWarranty => widget.isWarranty;

  @override
  void initState() {
    super.initState();
    if (Firebase.apps.isNotEmpty) {
      final user = FirebaseAuth.instance.currentUser;
      _name.text = user?.displayName ?? '';
      _email.text = user?.email ?? '';
      _mobile.text = user?.phoneNumber ?? '';
    }
    _loadProfileAndProductTypes();
  }

  Future<void> _loadProfileAndProductTypes() async {
    final user = Firebase.apps.isEmpty
        ? null
        : FirebaseAuth.instance.currentUser;
    if (user != null) {
      try {
        final profile = await CustomerProfileRepository().loadMine(
          userUid: user.uid,
        );
        if (mounted && profile != null) {
          if (_name.text.trim().isEmpty) _name.text = profile.name;
          if (_mobile.text.trim().isEmpty) _mobile.text = profile.mobileNumber;
          if (_location.text.trim().isEmpty) _location.text = profile.location;
        }
      } catch (_) {}
    }
    try {
      final categories = await CatalogueRepository().getCategories();
      final names = categories.map((category) => category.name.trim()).toSet();
      names.add('Others');
      if (mounted && names.isNotEmpty) {
        final values = names.toList()..sort();
        setState(() {
          _productTypes = values;
          _productType = values.first;
        });
      }
    } catch (_) {}
  }

  @override
  void dispose() {
    for (final controller in [
      _name,
      _email,
      _mobile,
      _model,
      _serial,
      _location,
      _message,
      _comments,
    ]) {
      controller.dispose();
    }
    super.dispose();
  }

  Future<void> _chooseDate({required bool installation}) async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: installation
          ? (_installationDate ?? _purchaseDate ?? now)
          : (_purchaseDate ?? now),
      firstDate: DateTime(1980),
      lastDate: now,
    );
    if (picked == null || !mounted) return;
    setState(() {
      if (installation) {
        _installationDate = picked;
      } else {
        _purchaseDate = picked;
        _purchaseDateError = null;
      }
    });
  }

  Future<void> _pickPhoto(ImageSource source) async {
    try {
      final picked = await _picker.pickImage(
        source: source,
        maxWidth: 1600,
        maxHeight: 1600,
        imageQuality: 85,
      );
      if (picked == null || !mounted) return;
      setState(() {
        _photo = picked;
        _photoError = null;
        _error = null;
      });
    } catch (_) {
      if (mounted) {
        setState(
          () => _error = 'Could not open the photo. Try the other option.',
        );
      }
    }
  }

  Future<void> _submit() async {
    FocusScope.of(context).unfocus();
    final valid = _formKey.currentState?.validate() ?? false;
    var ancillaryValid = true;
    setState(() {
      _purchaseDateError = _purchaseDate == null
          ? 'Choose the date of purchase.'
          : null;
      _photoError = _isWarranty && _photo == null
          ? 'Add a product photo to register the warranty.'
          : null;
      if (!_termsAccepted) {
        _error = _isWarranty
            ? 'Confirm the details and accept the warranty terms to continue.'
            : 'Confirm the details before submitting your AMC request.';
        ancillaryValid = false;
      } else {
        _error = null;
      }
    });
    if (!valid ||
        _purchaseDate == null ||
        (_isWarranty && _photo == null) ||
        !ancillaryValid) {
      return;
    }

    setState(() {
      _working = true;
      _progressLabel = _photo != null
          ? 'Uploading product photo…'
          : 'Submitting request…';
      _error = null;
    });
    try {
      final repo = CustomerRequestsRepository();
      final attachments = <String>[];
      if (_photo != null) {
        final cachedUrl = _uploadedUrlsByPath[_photo!.path];
        final url =
            cachedUrl ?? await repo.uploadServicePhoto(File(_photo!.path));
        _uploadedUrlsByPath[_photo!.path] = url;
        attachments.add(url);
      }
      if (mounted) setState(() => _progressLabel = 'Submitting request…');
      final result = _isWarranty
          ? await repo.submitWarranty(
              name: _name.text.trim(),
              email: _email.text.trim(),
              mobile: _mobile.text.trim(),
              productType: _productType!,
              productModel: _model.text.trim(),
              serial: _serial.text.trim(),
              purchaseDate: _dateValue(_purchaseDate!),
              installationDate: _installationDate == null
                  ? null
                  : _dateValue(_installationDate!),
              location: _location.text.trim(),
              message: _message.text.trim(),
              comments: _comments.text.trim(),
              attachments: attachments,
              termsAccepted: _termsAccepted,
            )
          : await repo.submitAmc(
              name: _name.text.trim(),
              email: _email.text.trim(),
              mobile: _mobile.text.trim(),
              productType: _productType!,
              productModel: _model.text.trim(),
              serial: _serial.text.trim(),
              purchaseDate: _dateValue(_purchaseDate!),
              installationDate: _installationDate == null
                  ? null
                  : _dateValue(_installationDate!),
              location: _location.text.trim(),
              message: _message.text.trim(),
              comments: _comments.text.trim(),
              attachments: attachments,
              termsAccepted: _termsAccepted,
            );
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          icon: const Icon(Icons.check_circle_outline, color: AppColors.blue),
          title: const Text('Request submitted'),
          content: Text(
            'Your ${_isWarranty ? 'warranty registration' : 'AMC request'} is recorded for review. Track it in My requests. Reference: ${result.id.substring(0, 8).toUpperCase()}',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Done'),
            ),
          ],
        ),
      );
      if (mounted) Navigator.pop(context);
    } on HttpException catch (error) {
      if (mounted) setState(() => _error = friendlyServerMessage(error.message));
    } catch (_) {
      if (mounted) {
        setState(
          () => _error = 'Could not submit the request. Check your connection and try again.',
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          _working = false;
          _progressLabel = null;
        });
      }
    }
  }

  String _dateValue(DateTime value) =>
      '${value.year.toString().padLeft(4, '0')}-'
      '${value.month.toString().padLeft(2, '0')}-'
      '${value.day.toString().padLeft(2, '0')}';

  String? _required(String? value) =>
      value?.trim().isNotEmpty == true ? null : 'This field is required.';

  String? _validEmail(String? value) {
    final normalized = value?.trim() ?? '';
    if (normalized.isEmpty) return 'Email is required.';
    if (!RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(normalized)) {
      return 'Enter a valid email address.';
    }
    if (Firebase.apps.isNotEmpty &&
        FirebaseAuth.instance.currentUser?.emailVerified != true) {
      return 'Verify your account email before submitting.';
    }
    return null;
  }

  String? _validMobile(String? value) {
    final normalized = value?.trim() ?? '';
    return RegExp(r'^\+?[0-9\s()-]{7,30}$').hasMatch(normalized)
        ? null
        : 'Enter a valid phone number.';
  }

  String _displayDate(DateTime? value) => value == null
      ? 'Select a date'
      : '${value.day.toString().padLeft(2, '0')}/'
            '${value.month.toString().padLeft(2, '0')}/'
            '${value.year}';

  Widget _section(String title, String subtitle, List<Widget> children) => Card(
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: const TextStyle(
              color: AppColors.ink,
              fontSize: 15,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 3),
          Text(
            subtitle,
            style: const TextStyle(color: AppColors.muted, fontSize: 12),
          ),
          const SizedBox(height: 14),
          ...children,
        ],
      ),
    ),
  );

  Widget _dateInput({required bool installation}) {
    final value = installation ? _installationDate : _purchaseDate;
    final error = installation ? null : _purchaseDateError;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        InkWell(
          onTap: _working
              ? null
              : () => _chooseDate(installation: installation),
          borderRadius: BorderRadius.circular(12),
          child: InputDecorator(
            decoration: InputDecoration(
              labelText: installation
                  ? 'Installation date'
                  : 'Date of purchase *',
              suffixIcon: const Icon(Icons.calendar_today_outlined),
              errorText: error,
            ),
            child: Text(
              _displayDate(value),
              style: TextStyle(
                color: value == null ? AppColors.muted : AppColors.ink,
              ),
            ),
          ),
        ),
        if (installation)
          const Padding(
            padding: EdgeInsets.only(left: 12, top: 4),
            child: Text(
              'Optional',
              style: TextStyle(color: AppColors.muted, fontSize: 11),
            ),
          ),
      ],
    );
  }

  Widget _photoPicker() {
    final image = _photo;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          _isWarranty ? 'Product photo *' : 'Product photo',
          style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
        ),
        const SizedBox(height: 8),
        if (image != null)
          ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: Image.file(
              File(image.path),
              height: 190,
              width: double.infinity,
              fit: BoxFit.cover,
            ),
          )
        else
          Container(
            height: 112,
            width: double.infinity,
            decoration: BoxDecoration(
              border: Border.all(color: AppColors.border),
              borderRadius: BorderRadius.circular(12),
              color: Colors.white,
            ),
            child: const Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(Icons.add_a_photo_outlined, color: AppColors.muted),
                SizedBox(height: 6),
                Text('Add a clear product or serial-label photo'),
                Text(
                  'PNG, JPG or WebP · up to 10 MB',
                  style: TextStyle(fontSize: 11, color: AppColors.muted),
                ),
              ],
            ),
          ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            OutlinedButton.icon(
              onPressed: _working
                  ? null
                  : () => _pickPhoto(ImageSource.gallery),
              icon: const Icon(Icons.photo_library_outlined),
              label: Text(image == null ? 'Choose photo' : 'Replace photo'),
            ),
            OutlinedButton.icon(
              onPressed: _working ? null : () => _pickPhoto(ImageSource.camera),
              icon: const Icon(Icons.photo_camera_outlined),
              label: const Text('Take photo'),
            ),
            if (image != null)
              TextButton.icon(
                onPressed: _working
                    ? null
                    : () => setState(() {
                        _photo = null;
                        _photoError = _isWarranty
                            ? 'Add a product photo to register the warranty.'
                            : null;
                      }),
                icon: const Icon(Icons.delete_outline),
                label: const Text('Remove'),
              ),
          ],
        ),
        if (_photoError != null)
          Padding(
            padding: const EdgeInsets.only(left: 12, top: 4),
            child: Text(
              _photoError!,
              style: TextStyle(
                color: Theme.of(context).colorScheme.error,
                fontSize: 12,
              ),
            ),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(_isWarranty ? 'Register warranty' : 'AMC request'),
    ),
    body: SafeArea(
      child: Form(
        key: _formKey,
        child: ListView(
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
          children: [
            Text(
              _isWarranty
                  ? 'Add the required product details and a clear product photo.'
                  : 'Share the equipment and site details so our team can review your AMC request.',
              style: const TextStyle(
                color: AppColors.muted,
                fontSize: 13,
                height: 1.5,
              ),
            ),
            const SizedBox(height: 12),
            _section(
              'Your details',
              'We will use these details to contact you about this request.',
              [
                TextFormField(
                  controller: _name,
                  maxLength: 180,
                  textCapitalization: TextCapitalization.words,
                  textInputAction: TextInputAction.next,
                  validator: _required,
                  decoration: const InputDecoration(labelText: 'Full name *'),
                ),
                const SizedBox(height: 10),
                TextFormField(
                  controller: _email,
                  readOnly: true,
                  keyboardType: TextInputType.emailAddress,
                  validator: _validEmail,
                  decoration: const InputDecoration(labelText: 'Email *'),
                ),
                const SizedBox(height: 10),
                TextFormField(
                  controller: _mobile,
                  maxLength: 30,
                  keyboardType: TextInputType.phone,
                  textInputAction: TextInputAction.next,
                  validator: _validMobile,
                  decoration: const InputDecoration(
                    labelText: 'Phone number *',
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            _section(
              'Product details',
              'Product category, model and serial number are required.',
              [
                DropdownButtonFormField<String>(
                  isExpanded: true,
                  value: _productTypes.contains(_productType)
                      ? _productType
                      : null,
                  items: _productTypes
                      .map(
                        (name) => DropdownMenuItem(
                          value: name,
                          child: Text(
                            name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      )
                      .toList(growable: false),
                  onChanged: _working
                      ? null
                      : (value) => setState(() => _productType = value),
                  validator: (value) =>
                      value == null ? 'Choose a product type.' : null,
                  decoration: const InputDecoration(
                    labelText: 'Product type *',
                  ),
                ),
                const SizedBox(height: 10),
                TextFormField(
                  controller: _model,
                  maxLength: 180,
                  textCapitalization: TextCapitalization.words,
                  textInputAction: TextInputAction.next,
                  validator: _required,
                  decoration: const InputDecoration(
                    labelText: 'Model / product name *',
                  ),
                ),
                const SizedBox(height: 10),
                TextFormField(
                  controller: _serial,
                  maxLength: 120,
                  textCapitalization: TextCapitalization.characters,
                  textInputAction: TextInputAction.next,
                  validator: _required,
                  decoration: const InputDecoration(
                    labelText: 'Serial number *',
                    helperText:
                        'Enter it exactly as printed on the product label.',
                  ),
                ),
                const SizedBox(height: 8),
                _dateInput(installation: false),
                const SizedBox(height: 12),
                _dateInput(installation: true),
              ],
            ),
            const SizedBox(height: 12),
            _section(
              'Installation & notes',
              'Tell us where the product is installed.',
              [
                TextFormField(
                  controller: _location,
                  minLines: 2,
                  maxLines: 4,
                  maxLength: 1000,
                  textCapitalization: TextCapitalization.sentences,
                  validator: (value) =>
                      (value?.trim().length ?? 0) >= 5 ? null : 'Enter the installation address (at least 5 characters).',
                  decoration: const InputDecoration(
                    labelText: 'Installed at (address) *',
                  ),
                ),
                const SizedBox(height: 10),
                TextFormField(
                  controller: _message,
                  minLines: 2,
                  maxLines: 4,
                  maxLength: 4000,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: InputDecoration(
                    labelText: _isWarranty
                        ? 'Message'
                        : 'AMC requirements or message',
                    alignLabelWithHint: true,
                  ),
                ),
                const SizedBox(height: 10),
                TextFormField(
                  controller: _comments,
                  minLines: 2,
                  maxLines: 4,
                  maxLength: 4000,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: const InputDecoration(
                    labelText: 'Comments / additional information',
                    alignLabelWithHint: true,
                  ),
                ),
                const SizedBox(height: 8),
                _photoPicker(),
              ],
            ),
            const SizedBox(height: 12),
            Card(
              child: CheckboxListTile(
                value: _termsAccepted,
                onChanged: _working
                    ? null
                    : (value) => setState(() {
                        _termsAccepted = value ?? false;
                        if (_termsAccepted) _error = null;
                      }),
                controlAffinity: ListTileControlAffinity.leading,
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 4,
                ),
                title: Text(
                  _isWarranty
                      ? 'I confirm these details are accurate and accept the warranty terms and conditions.'
                      : 'I confirm these details are accurate and agree that EnerTech may contact me about this AMC request.',
                  style: const TextStyle(fontSize: 12, height: 1.4),
                ),
              ),
            ),
            if (_purchaseDateError != null ||
                _photoError != null ||
                _error != null) ...[
              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.errorContainer,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  _error ?? _photoError ?? _purchaseDateError!,
                  style: TextStyle(
                    color: Theme.of(context).colorScheme.onErrorContainer,
                  ),
                ),
              ),
            ],
            const SizedBox(height: 12),
            FilledButton.icon(
              onPressed: _working ? null : _submit,
              icon: _working
                  ? const SizedBox.square(
                      dimension: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.send_outlined),
              label: Text(
                _progressLabel ??
                    (_isWarranty ? 'Register warranty' : 'Submit AMC request'),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}
