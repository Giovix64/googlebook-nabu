#!/gbos/busybox sh
# Pre-init "leggero": carica per primi i moduli di base (rpmh, clock, power domain, interconnect,
# pinctrl, IOMMU, PMIC, regolatori, PHY USB) e poi passa subito ad Android, senza gadget né attese.
# Con questo ordine Android arriva al secondo stadio; senza, schermo nero (vedi PIANO.md).
B=/gbos/busybox
$B mount -t proc proc /proc
for m in cmd_db qcom_rpmh clk_rpmh rpmhpd qcom_pdc qnoc_sm8150 icc_rpmh icc_bcm_voter gcc_sm8150 \
         pinctrl_sm8150 arm_smmu spmi_pmic_arb qcom_spmi_pmic qcom_rpmh_regulator \
         phy_qcom_snps_femto_v2 phy_qcom_qmp_combo qcom_usb_vbus_regulator qcom_pmic_tcpm; do
  $B modprobe -q $m 2>/dev/null
done
$B umount /proc
$B rm -rf "/lib/modules/$($B uname -r)"
exec /init.real "$@"
