import 'package:flutter/material.dart';
import '../models/purchase_model.dart';
import '../services/db_helper.dart';
import '../utils/helpers.dart';

class PurchasesScreen extends StatefulWidget {
  const PurchasesScreen({super.key});
  @override State<PurchasesScreen> createState() => _PurchasesScreenState();
}
class _PurchasesScreenState extends State<PurchasesScreen> {
  List<Purchase> _items = [];
  bool _loading = true;
  @override void initState() { super.initState(); _load(); }
  Future<void> _load() async { final x = await DbHelper.instance.getPurchases(); if (mounted) setState(() { _items = x; _loading = false; }); }
  Future<void> _edit([Purchase? p]) async { final changed = await showDialog<bool>(context: context, builder: (_) => _PurchaseForm(purchase: p)); if (changed == true) _load(); }
  Future<void> _delete(Purchase p) async {
    if (p.id == null) return;
    final ok = await showDialog<bool>(context: context, builder: (_) => AlertDialog(
      title: const Text('حذف الشراء'), content: const Text('هل تريد حذف هذا السجل?'),
      actions: [TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('إلغاء')), FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('حذف'))],
    ));
    if (ok == true) { await DbHelper.instance.deletePurchase(p.id!); _load(); }
  }
  @override Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('المشتريات')),
    floatingActionButton: FloatingActionButton.extended(onPressed: () => _edit(), icon: const Icon(Icons.add_shopping_cart), label: const Text('إضافة شراء')),
    body: _loading ? const Center(child: CircularProgressIndicator()) : _items.isEmpty ? const Center(child: Text('لا توجد مشتريات مسجلة')) : ListView.builder(
      padding: const EdgeInsets.all(16), itemCount: _items.length,
      itemBuilder: (c, i) { final p = _items[i]; return Card(child: ListTile(isThreeLine: true, leading: CircleAvatar(child: Icon(_icon(p.category))), title: Text('${purchaseCategoryText(p.category)} — ${p.invoiceNumber.isEmpty ? 'بدون فاتورة' : p.invoiceNumber}'), subtitle: Text('التاريخ: ${p.purchaseDate}\n${_summary(p)}\nالإجمالي: ${p.total.toStringAsFixed(2)}'), onTap: () => _edit(p), trailing: IconButton(icon: const Icon(Icons.delete_outline), onPressed: () => _delete(p)))); },
    ),
  );
  IconData _icon(PurchaseCategory c) => c == PurchaseCategory.cables ? Icons.cable : c == PurchaseCategory.switches ? Icons.device_hub : c == PurchaseCategory.boxes ? Icons.inventory_2 : Icons.shopping_bag;
  String _summary(Purchase p) { switch (p.category) { case PurchaseCategory.broadcastingDevices: return '${p.deviceType} ${p.model}'; case PurchaseCategory.cables: return '${p.cableType} — ${p.meterQuantity} متر'; case PurchaseCategory.switches: return '${p.switchClass} — ${p.type} ${p.model} — كمية ${p.quantity}'; case PurchaseCategory.boxes: return 'مقاس ${p.size} — كمية ${p.quantity}'; case PurchaseCategory.other: return '${p.type} — كمية ${p.quantity}'; } }
}

class _PurchaseForm extends StatefulWidget {
  final Purchase? purchase;
  const _PurchaseForm({this.purchase});
  @override State<_PurchaseForm> createState() => _PurchaseFormState();
}
class _PurchaseFormState extends State<_PurchaseForm> {
  final formKey = GlobalKey<FormState>();
  late PurchaseCategory category;
  late DateTime date;
  late final TextEditingController invoice, notes, deviceType, model, cableType, meterQty, meterPrice, switchClass, qty, type, size, price;
  @override void initState() { super.initState(); final p = widget.purchase; category = p?.category ?? PurchaseCategory.broadcastingDevices; date = DateTime.tryParse(p?.purchaseDate ?? '') ?? DateTime.now(); TextEditingController c(String? v) => TextEditingController(text: v ?? ''); invoice=c(p?.invoiceNumber); notes=c(p?.notes); deviceType=c(p?.deviceType); model=c(p?.model); cableType=c(p?.cableType); meterQty=c('${p?.meterQuantity ?? ''}'); meterPrice=c('${p?.meterPrice ?? ''}'); switchClass=c(p?.switchClass); qty=c('${p?.quantity ?? ''}'); type=c(p?.type); size=c(p?.size); price=c('${p?.price ?? ''}'); }
  @override void dispose() { for (final c in [invoice,notes,deviceType,model,cableType,meterQty,meterPrice,switchClass,qty,type,size,price]) c.dispose(); super.dispose(); }
  double n(TextEditingController c) => double.tryParse(c.text.trim()) ?? 0;
  Widget f(TextEditingController c, String label, {bool required=false}) => TextFormField(controller:c, decoration:fieldDecoration(label, icon:Icons.edit), keyboardType: label.contains('سعر') || label.contains('كمية') || label.contains('متر') ? const TextInputType.numberWithOptions(decimal:true) : null, validator: required ? (v) => v == null || v.trim().isEmpty ? 'الرجاء إدخال $label' : null : null);
  Future<void> save() async { if (!formKey.currentState!.validate()) return; final p=Purchase(id:widget.purchase?.id,category:category,invoiceNumber:invoice.text.trim(),purchaseDate:formatDate(date),notes:notes.text.trim(),deviceType:deviceType.text.trim(),model:model.text.trim(),cableType:cableType.text.trim(),meterQuantity:n(meterQty),meterPrice:n(meterPrice),switchClass:switchClass.text.trim(),quantity:n(qty),type:type.text.trim(),size:size.text.trim(),price:n(price)); if(p.id==null) await DbHelper.instance.insertPurchase(p); else await DbHelper.instance.updatePurchase(p); if(mounted) Navigator.pop(context,true); }
  @override Widget build(BuildContext context) { final d=<Widget>[]; switch(category) { case PurchaseCategory.broadcastingDevices: d.addAll([f(deviceType,'نوع الجهاز',required:true),f(model,'الموديل',required:true),f(price,'السعر')]); break; case PurchaseCategory.cables: d.addAll([DropdownButtonFormField<String>(decoration:fieldDecoration('نوع السلك',icon:Icons.cable),items:const ['كهرباء','بيانات FTP','بيانات SFTP'].map((x)=>DropdownMenuItem(value:x,child:Text(x))).toList(),onChanged:(x)=>cableType.text=x??'',validator:(x)=>x==null?'اختر نوع السلك':null),f(meterQty,'كمية المتر',required:true),f(meterPrice,'سعر المتر',required:true)]); break; case PurchaseCategory.switches: d.addAll([DropdownButtonFormField<String>(decoration:fieldDecoration('الفئة',icon:Icons.speed),items:const ['على 100','على 1000'].map((x)=>DropdownMenuItem(value:x,child:Text(x))).toList(),onChanged:(x)=>switchClass.text=x??'',validator:(x)=>x==null?'اختر الفئة':null),f(qty,'الكمية',required:true),f(type,'النوع'),f(model,'الموديل'),f(price,'السعر')]); break; case PurchaseCategory.boxes: d.addAll([f(size,'المقاس',required:true),f(qty,'الكمية',required:true),f(price,'السعر')]); break; case PurchaseCategory.other: d.addAll([f(type,'النوع',required:true),f(qty,'الكمية',required:true),f(price,'السعر')]); }
    return AlertDialog(title:Text(widget.purchase==null?'إضافة شراء':'تعديل الشراء'),content:SizedBox(width:560,child:SingleChildScrollView(child:Form(key:formKey,child:Column(mainAxisSize:MainAxisSize.min,children:[DropdownButtonFormField<PurchaseCategory>(value:category,decoration:fieldDecoration('الصنف',icon:Icons.category),items:PurchaseCategory.values.map((x)=>DropdownMenuItem(value:x,child:Text(purchaseCategoryText(x)))).toList(),onChanged:(x){if(x!=null)setState(()=>category=x);}),f(invoice,'رقم الفاتورة'),ListTile(contentPadding:EdgeInsets.zero,leading:const Icon(Icons.event),title:Text('تاريخ الشراء: ${formatDate(date)}'),onTap:()async{final x=await showDatePicker(context:context,initialDate:date,firstDate:DateTime(2010),lastDate:DateTime.now());if(x!=null)setState(()=>date=x);}),...d,f(notes,'ملاحظات أخرى')])),),actions:[TextButton(onPressed:()=>Navigator.pop(context),child:const Text('إلغاء')),FilledButton(onPressed:save,child:const Text('حفظ'))]));
  }
}
